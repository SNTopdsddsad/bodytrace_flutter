import 'package:integration_test/integration_test.dart';
import '../test/supplement_library_and_trends_widget_test.dart' as scenarios;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  scenarios.registerD1Scenarios(device: true);
}
