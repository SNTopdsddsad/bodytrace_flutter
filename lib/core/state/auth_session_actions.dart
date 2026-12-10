/// 会话冷启动引导、在线验签同步、断网重连、服务端地址切换与登录认证动作。
///
/// 负责处理 Token 验签、离线快照无缝首屏垫底、HTTP 401 过期回调及手机验证码/邮箱登录。
part of 'app_state.dart';

/// 认证引导、重连与登录激活内部实现扩展。
extension AuthSessionActions on BodyTraceController {
  /// 冷启动引导：恢复外观与拍照偏好、校验服务端地址、先渲染本机快照再后台验签同步。
  ///
  /// 外层包裹异常兜底，确保任何本地存储或原生通道异常都不会使应用永久停留在启动过渡页。
  Future<void> _bootstrapImpl() async {
    var session = _sessionEpoch;
    try {
      await _bootstrapBody(session);
    } catch (_) {
      if (mounted && _data.mode == AppSessionMode.booting) {
        _resetSession(
          message: '启动初始化遇到异常，请重新登录或重试连接。',
          clearSnapshots: false,
        );
      }
    }
  }

  Future<void> _bootstrapBody(int session) async {
    _prefs ??= await AppPreferences.create();
    if (!_currentSession(session)) return;
    // 若冷启动期间用户尚未手动改动偏好，则用磁盘持久化值回填。
    if (!_captureModeTouched) {
      final savedCaptureMode = CaptureMode.tryParse(
        _prefs?.getString(StorageKeys.lastCaptureMode),
      );
      if (savedCaptureMode != null) {
        _lastCaptureMode = savedCaptureMode;
      }
    }
    var restoredThemeMode = _data.themeMode;
    if (!_themeModeTouched) {
      final savedTheme = parseThemeMode(
        _prefs?.getString(StorageKeys.themeMode),
      );
      if (savedTheme != null) {
        restoredThemeMode = savedTheme;
      }
    }
    var restoredCaptureDefault = _data.captureDefaultMode;
    if (!_captureDefaultTouched) {
      final savedDefault = CaptureDefaultMode.tryParse(
        _prefs?.getString(StorageKeys.captureDefaultMode),
      );
      if (savedDefault != null) {
        restoredCaptureDefault = savedDefault;
      }
    }
    if (restoredThemeMode != _data.themeMode ||
        restoredCaptureDefault != _data.captureDefaultMode) {
      _data = _data.copyWith(
        themeMode: restoredThemeMode,
        captureDefaultMode: restoredCaptureDefault,
      );
    }
    final seenOnboarding = _prefs?.getString(StorageKeys.onboardingSeen) == '1';
    final savedUrl = _prefs?.getString(StorageKeys.apiBaseUrl);
    final invalidSavedUrl =
        savedUrl != null && AppConfig.serverUri(savedUrl) == null;
    final baseUrl = (savedUrl != null && !invalidSavedUrl)
        ? AppConfig.normalizeBaseUrl(savedUrl)
        : AppConfig.defaultBaseUrl();
    _api.setBaseUrl(baseUrl);

    await _removeLegacyAiKeys().catchError((Object _) {});
    final token = await _secureStore
        .read(StorageKeys.authToken)
        .catchError((Object _) => null);
    if (!_currentSession(session)) return;
    final today = BizDate.today();

    _data = _data.copyWith(
      baseUrl: baseUrl,
      today: today,
      selectedDate: today,
      deepSeekKeyConfigured: false,
      onboardingCompleted: seenOnboarding,
    );

    if (invalidSavedUrl) {
      _resetSession(message: '之前保存的服务端地址无效，请确认地址后重新登录。');
      await _changeAuthStorage(() async {
        await _deleteSessionKeys();
        await _prefs!.remove(StorageKeys.apiBaseUrl);
      });
      await _snapshotQueue;
      return;
    }
    if (token == null || token.trim().isEmpty) {
      _snapshot = null;
      _data = _data.copyWith(
        mode: AppSessionMode.signedOut,
        busy: false,
        hasSavedSession: false,
        isOfflineCached: false,
        onboardingCompleted: seenOnboarding,
      );
      return;
    }

    // 已有登录凭据的老用户或覆盖安装用户直接标记已看过引导，避免打扰。
    if (!seenOnboarding) {
      _data = _data.copyWith(onboardingCompleted: true);
      final prefs = _prefs;
      if (prefs != null) {
        unawaited(
          prefs
              .setString(StorageKeys.onboardingSeen, '1')
              .catchError((Object _) {}),
        );
      }
    }

    _api.setBearerToken(token);
    final origin = normalizeSnapshotOrigin(baseUrl);
    final cached = await _queueSnapshot(
      () => _snapshotCache.readLatestForOrigin(origin),
    ).catchError((Object _) => null);
    if (!_currentSession(session)) return;

    // 命中本机离线快照时立即切入可浏览的离线缓存态，并在进入 live 会话前推进 sessionEpoch。
    final hasCachedSnapshot = cached != null;
    if (hasCachedSnapshot) {
      if (_data.mode != AppSessionMode.live ||
          _data.user?.id != cached.user.id) {
        session = ++_sessionEpoch;
      }
      final pending = await _recoverPendingMealPhotos(baseUrl, cached.user.id);
      if (!_currentSession(session)) return;
      _snapshot = cached;
      _data = _data.copyWith(
        mode: AppSessionMode.live,
        sessionEpoch: session,
        user: cached.user,
        summary: cached.summaryFor(today),
        measurements: cached.measurements,
        supplements: cached.supplementsFor(today),
        goals: cached.goals,
        profile: cached.profile,
        foods: cached.foods,
        recentFoods: cached.recentFoods,
        foodsLoaded: cached.foodsLoaded,
        pendingPhotos: pending,
        isOfflineCached: true,
        hasSavedSession: false,
        busy: false,
        errorMessage: null,
      );
    }

    await _verifySessionAndSync(
      token: token,
      baseUrl: baseUrl,
      session: session,
      hadSnapshot: hasCachedSnapshot,
      emitOfflineFailureNotice: false,
    );
  }

  /// 向服务端校验会话有效性并拉取全量最新数据；临时断网时保留 Token 与本机离线快照。
  Future<bool> _verifySessionAndSync({
    required String token,
    required String baseUrl,
    required int session,
    required bool hadSnapshot,
    required bool emitOfflineFailureNotice,
  }) async {
    var activeVerify = ++_verifySeq;
    var activeSession = session;
    var canKeepOfflineSnapshot = hadSnapshot;
    bool isCurrentVerify() =>
        _currentSession(activeSession) && activeVerify == _verifySeq;

    _api.setBearerToken(token);
    try {
      final user = await _authRepo.getSession();
      if (!isCurrentVerify()) return false;
      if (user == null) {
        _resetSession();
        await _changeAuthStorage(_deleteSessionKeys);
        await _snapshotQueue;
        return false;
      }
      // 若服务端返回的 userId 与离线快照账号不一致，立即清空旧账号残留数据。
      if (_data.user != null && _data.user!.id != user.id) {
        _resetSession(baseUrl: baseUrl);
        activeSession = _sessionEpoch;
        activeVerify = _verifySeq;
        canKeepOfflineSnapshot = false;
        await _snapshotQueue;
        if (!isCurrentVerify()) return false;
        _api.setBearerToken(token);
      }
      // 从 booting / signedOut（含断网重连恢复）首次激活 live 会话时递增 sessionEpoch；
      // 若上方离线快照已为同一账号推进过代数，则保持同一 activeSession 不重复递增。
      if (_data.mode != AppSessionMode.live || _data.user?.id != user.id) {
        activeSession = ++_sessionEpoch;
      }
      final pending = await _recoverPendingMealPhotos(baseUrl, user.id);
      if (!isCurrentVerify()) return false;
      await _restoreAiConfig(user.id, activeSession);
      if (!isCurrentVerify()) return false;
      _data = _data.copyWith(
        mode: AppSessionMode.live,
        sessionEpoch: activeSession,
        user: user,
        pendingPhotos: pending,
        deepSeekKeyConfigured: _aiConfig != null,
        hasSavedSession: false,
        errorMessage: null,
      );
      final synced = await _refreshAllInternal(
        suppressErrorOnOfflineCache: _data.isOfflineCached,
      );
      if (!isCurrentVerify()) return false;
      if (!synced && emitOfflineFailureNotice) {
        _emitOfflineNotice('暂未连上服务器，已继续展示上次同步内容。');
      }
      return synced;
    } catch (error) {
      if (!isCurrentVerify()) return false;
      if (error is ApiException && error.isUnauthorized) {
        _resetSession(message: '会话已过期，请重新登录。');
        await _changeAuthStorage(_deleteSessionKeys);
        await _snapshotQueue;
        return false;
      }
      // 瞬态网络故障或 5xx 时保留鉴权凭据与离线快照，避免断网直接踢出用户。
      if (canKeepOfflineSnapshot ||
          (_data.mode == AppSessionMode.live && _data.isOfflineCached)) {
        _data = _data.copyWith(
          busy: false,
          sessionEpoch: _sessionEpoch,
          isOfflineCached: true,
          hasSavedSession: false,
        );
        if (emitOfflineFailureNotice) {
          _emitOfflineNotice('暂未连上服务器，已继续展示上次同步内容。');
        }
        return false;
      }
      _resetSession(
        baseUrl: baseUrl,
        message: '暂未连上服务器，请检查网络后重试连接。',
        hasSavedSession: true,
        clearSnapshots: false,
      );
      return false;
    }
  }

  /// 重试恢复离线缓存会话或尚未验签通过的已保存 Token。
  Future<bool> _reconnectSessionImpl() async {
    if (_reconnecting) return false;
    if (_data.mode == AppSessionMode.signedOut) {
      if (!_data.hasSavedSession) return false;
      _reconnecting = true;
      _data = _data.copyWith(busy: true, errorMessage: null);
      try {
        await bootstrap();
        return _data.mode == AppSessionMode.live && !_data.isOfflineCached;
      } finally {
        _reconnecting = false;
      }
    }
    if (_data.mode != AppSessionMode.live) return false;
    if (!_data.isOfflineCached) {
      await refreshAll();
      return _data.errorMessage == null;
    }
    final session = _sessionEpoch;
    final token = await _secureStore.read(StorageKeys.authToken);
    if (!_currentSession(session)) return false;
    if (token == null || token.trim().isEmpty) {
      _resetSession(message: '会话已过期，请重新登录。');
      await _changeAuthStorage(_deleteSessionKeys);
      await _snapshotQueue;
      return false;
    }
    _reconnecting = true;
    _data = _data.copyWith(busy: true, errorMessage: null);
    try {
      return await _verifySessionAndSync(
        token: token,
        baseUrl: _data.baseUrl,
        session: session,
        hadSnapshot: true,
        emitOfflineFailureNotice: true,
      );
    } finally {
      _reconnecting = false;
    }
  }

  /// HTTP 401 全局回调：注销进行中时交由注销对账流程接管，其余情况重置会话并擦除密钥。
  Future<void> _handleUnauthorized() async {
    if (_data.mode != AppSessionMode.live) return;
    // 注销请求在途时保留 401 给 `_reconcileUncertainAccountDeletion` 判断并清理原图缓存。
    if (_deletingAccountInFlight) return;
    _resetSession(message: '会话已过期，请重新登录。');
    await _changeAuthStorage(_deleteSessionKeys);
    await _snapshotQueue;
  }

  /// 更新服务端基础地址；若 Origin 变更则立即退出旧账号并清空跨源快照与凭据。
  Future<void> _updateBaseUrlImpl(String rawUrl) async {
    final normalized = AppConfig.normalizeBaseUrl(rawUrl);
    final uri = AppConfig.serverUri(normalized);
    if (uri == null) {
      throw const ApiException(message: '请输入完整的 HTTP 或 HTTPS 服务端地址。');
    }
    if (normalized == _data.baseUrl) return;
    final changedOrigin = uri.origin != Uri.parse(_data.baseUrl).origin;
    if (changedOrigin) {
      _resetSession(baseUrl: normalized);
    }
    _api.setBaseUrl(normalized);
    if (!changedOrigin) _data = _data.copyWith(baseUrl: normalized);
    await _changeAuthStorage(() async {
      if (changedOrigin) await _deleteSessionKeys();
      _prefs ??= await AppPreferences.create();
      await _prefs!.setString(StorageKeys.apiBaseUrl, normalized);
    });
    if (changedOrigin) await _snapshotQueue;
  }

  /// 发送手机短信验证码。
  Future<void> _sendPhoneOtpImpl(String phone) async {
    await _authRepo.sendPhoneOtp(phone);
  }

  /// 使用手机号与短信验证码登录并激活在线会话（认证成功前不提前发布新 `sessionEpoch`）。
  Future<void> _signInWithPhoneOtpImpl({
    required String phone,
    required String code,
  }) async {
    final startEpoch = _sessionEpoch;
    final attempt = ++_loginSeq;
    _data = _data.copyWith(busy: true, errorMessage: null);
    try {
      final session = await _authRepo.verifyPhoneOtp(
        phoneNumber: phone,
        code: code,
      );
      if (!_currentSession(startEpoch) || _loginSeq != attempt) return;
      await _activateLiveSession(session, ++_sessionEpoch);
    } catch (error) {
      if (!_currentSession(startEpoch) || _loginSeq != attempt) return;
      _data = _data.copyWith(busy: false, errorMessage: _err(error));
      rethrow;
    }
  }

  /// 使用邮箱与密码登录并激活在线会话（认证成功前不提前发布新 `sessionEpoch`）。
  Future<void> _signInWithEmailImpl({
    required String email,
    required String password,
  }) async {
    final startEpoch = _sessionEpoch;
    final attempt = ++_loginSeq;
    _data = _data.copyWith(busy: true, errorMessage: null);
    try {
      final session = await _authRepo.signInWithEmail(
        email: email,
        password: password,
      );
      if (!_currentSession(startEpoch) || _loginSeq != attempt) return;
      await _activateLiveSession(session, ++_sessionEpoch);
    } catch (error) {
      if (!_currentSession(startEpoch) || _loginSeq != attempt) return;
      _data = _data.copyWith(busy: false, errorMessage: _err(error));
      rethrow;
    }
  }

  /// 持久化新会话 Token、清理旧快照缓存、恢复同账号 AI 配置并拉取首屏数据。
  Future<void> _activateLiveSession(AuthSession session, int epoch) async {
    if (!_currentSession(epoch)) return;
    final url = _data.baseUrl;
    await _changeAuthStorage(() async {
      _prefs ??= await AppPreferences.create();
      await _prefs!.setString(StorageKeys.apiBaseUrl, url);
      await _prefs!.setString(StorageKeys.onboardingSeen, '1');
      await _secureStore.write(StorageKeys.authToken, session.token);
    });
    if (!_currentSession(epoch)) return;
    _resetAiMemory();
    _resetSupplementWrites();
    _resetWorkoutSession();
    _snapshot = null;
    await _queueSnapshot(
      () => _snapshotCache.clearAll(),
    ).catchError((Object _) {});
    if (!_currentSession(epoch)) return;
    await _restoreAiConfig(session.user.id, epoch);
    if (!_currentSession(epoch)) return;
    _endPhotoSession();
    _clearingRecords = false;
    _deletingAccountInFlight = false;
    _pendingRestorationCheckOnFreshLogin = true;
    final pending = await _recoverPendingMealPhotos(url, session.user.id);
    if (!_currentSession(epoch)) return;
    _api.setBearerToken(session.token);
    final today = BizDate.today();
    _data = BodyTraceState(
      mode: AppSessionMode.live,
      sessionEpoch: _sessionEpoch,
      dataClearEpoch: _dataClearEpoch,
      aiRevision: _data.aiRevision + 1,
      trendsRevision: _data.trendsRevision + 1,
      workoutRevision: _data.workoutRevision + 1,
      workoutDraftRevision: _data.workoutDraftRevision + 1,
      photoGeneration: _photoGeneration,
      baseUrl: url,
      today: today,
      selectedDate: today,
      deepSeekKeyConfigured: _aiConfig != null,
      user: session.user,
      pendingPhotos: pending,
      themeMode: _data.themeMode,
      captureDefaultMode: _data.captureDefaultMode,
      onboardingCompleted: true,
    );
    await refreshAll();
  }

  /// 标记用户已完成首次进入的欢迎引导并持久化到本地偏好。
  Future<void> _completeOnboardingImpl() async {
    _data = _data.copyWith(onboardingCompleted: true);
    await _changeAuthStorage(() async {
      _prefs ??= await AppPreferences.create();
      await _prefs!.setString(StorageKeys.onboardingSeen, '1');
    });
  }

  /// 若本次重新登录触发了 7 天注销冷静期自动恢复，去重后发射欢迎恢复提示。
  void _maybeEmitAccountRestoredNotice({
    required String? userId,
    required String? deletionRestoredAt,
  }) {
    if (!mounted || userId == null || userId.trim().isEmpty) return;
    if (!BodyTraceController.isRecentAccountRestoration(
      deletionRestoredAt,
      nowUtc: _nowUtc(),
    )) {
      return;
    }
    final normalizedTs = deletionRestoredAt!.trim();
    final ackKey =
        '${normalizeSnapshotOrigin(_data.baseUrl)}|${userId.trim()}|$normalizedTs';
    if (_acknowledgedRestorationKeys.contains(ackKey) ||
        _prefs?.getString(BodyTraceController._kLastRestoredNoticeAckKey) ==
            ackKey) {
      return;
    }
    _acknowledgedRestorationKeys.add(ackKey);
    final prefs = _prefs;
    if (prefs != null) {
      unawaited(
        prefs
            .setString(BodyTraceController._kLastRestoredNoticeAckKey, ackKey)
            .catchError((Object _) {}),
      );
    }
    _data = _data.copyWith(accountRestoredNotice: '欢迎回来，已自动撤销注销申请');
  }
}
