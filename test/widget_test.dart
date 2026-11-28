import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stl_print_bridge/data/repositories/stl_catalog_repository.dart';
import 'package:stl_print_bridge/data/services/platform/file_bridge_stub.dart';
import 'package:stl_print_bridge/data/services/slicer_bridge_service.dart';
import 'package:stl_print_bridge/main.dart';
import 'package:stl_print_bridge/ui/features/catalog/view_models/catalog_view_model.dart';

void main() {
  testWidgets('STL Print Bridge renders community catalog and slicer sheet',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});

    final fileBridge = createPlatformFileBridge();
    final repo = StlCatalogRepository(fileBridge: fileBridge);
    final bridge = SlicerBridgeService(fileBridge: fileBridge);
    final vm = CatalogViewModel(repository: repo, bridgeService: bridge);
    await vm.initialize();

    await tester.pumpWidget(StlPrintBridgeApp(viewModel: vm));
    await tester.pumpAndSettle();

    expect(find.text('STL Print Bridge'), findsOneWidget);
    expect(find.text('STL Ekle / Paylaş'), findsOneWidget);
    expect(find.textContaining('XYZ Hassas Kalibrasyon Küpü'), findsOneWidget);

    // Ensure button is scrolled into view on 800x600 test viewport before tapping
    final sendButton = find.text('Yazıcı Uygulamasına Gönder').first;
    await tester.ensureVisible(sendButton);
    await tester.pumpAndSettle();
    await tester.tap(sendButton);
    await tester.pumpAndSettle();

    expect(
      find.text('Yazıcı / Slicer Uygulamasına Doğrudan Gönder'),
      findsOneWidget,
    );
    expect(find.text('Bambu Handy'), findsWidgets);
    expect(find.text('Bambu Studio'), findsWidgets);
    expect(find.text('Creality Cloud'), findsWidgets);
    expect(find.text('Flash Studio (Orca-Flashforge)'), findsWidgets);
  });
}
