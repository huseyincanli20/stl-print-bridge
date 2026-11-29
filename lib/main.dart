import 'package:flutter/material.dart';

import 'data/repositories/stl_catalog_repository.dart';
import 'data/services/cloudflare_r2_service.dart';
import 'data/services/platform/file_bridge.dart';
import 'data/services/slicer_bridge_service.dart';
import 'data/services/supabase_service.dart';
import 'ui/core/app_theme.dart';
import 'ui/features/catalog/view_models/catalog_view_model.dart';
import 'ui/features/home/views/home_shell_view.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final fileBridge = createPlatformFileBridge();
  final supabaseService = SupabaseCloudService();
  final r2StorageService = CloudflareR2StorageService(
    supabaseService: supabaseService,
  );
  final catalogRepository = StlCatalogRepository(
    fileBridge: fileBridge,
    supabaseService: supabaseService,
    r2StorageService: r2StorageService,
  );
  final slicerBridgeService = SlicerBridgeService(
    fileBridge: fileBridge,
    r2Storage: r2StorageService,
  );
  final catalogViewModel = CatalogViewModel(
    repository: catalogRepository,
    bridgeService: slicerBridgeService,
    supabaseService: supabaseService,
  )..initialize();

  runApp(StlPrintBridgeApp(viewModel: catalogViewModel));
}

class StlPrintBridgeApp extends StatelessWidget {
  const StlPrintBridgeApp({super.key, required this.viewModel});

  final CatalogViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'STL Print Bridge',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme(),
      home: HomeShellView(viewModel: viewModel),
    );
  }
}
