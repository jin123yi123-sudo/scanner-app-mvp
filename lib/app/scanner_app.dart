import 'package:flutter/material.dart';
import 'package:scanner_app_mvp/app/app_dependencies.dart';
import 'package:scanner_app_mvp/app/app_routes.dart';
import 'package:scanner_app_mvp/core/theme/app_theme.dart';
import 'package:scanner_app_mvp/features/edit/presentation/crop_edit_page.dart';
import 'package:scanner_app_mvp/features/edit/presentation/edit_page.dart';
import 'package:scanner_app_mvp/features/export_pdf/presentation/export_page.dart';
import 'package:scanner_app_mvp/features/home/presentation/home_page.dart';
import 'package:scanner_app_mvp/features/scan/presentation/scanner_page.dart';
import 'package:scanner_app_mvp/shared/presentation/error_page.dart';

class ScannerApp extends StatelessWidget {
  const ScannerApp({
    required this.dependencies,
    super.key,
  });

  final AppDependencies dependencies;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '智能扫描',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      initialRoute: AppRoutes.home,
      onGenerateRoute: _onGenerateRoute,
    );
  }

  Route<dynamic> _onGenerateRoute(RouteSettings settings) {
    final routeUri = Uri.tryParse(settings.name ?? AppRoutes.home);
    final routePath = routeUri?.path ?? settings.name;

    return MaterialPageRoute<dynamic>(
      settings: settings,
      builder: (context) {
        switch (routePath) {
          case AppRoutes.home:
            return HomePage(
              documentRepository: dependencies.documentRepository,
            );
          case AppRoutes.scanner:
            return ScannerPage(
              scannerService: dependencies.scannerService,
              imagePickerService: dependencies.imagePickerService,
            );
          case AppRoutes.edit:
            final args = settings.arguments;
            if (args is! EditPageArgs) {
              return _routeArgumentErrorPage(
                context,
                routeName: AppRoutes.edit,
                expectedType: 'EditPageArgs',
              );
            }

            return EditPage(
              documentId: args.documentId,
              initialPageIndex: args.initialPageIndex,
              documentRepository: dependencies.documentRepository,
              ocrService: dependencies.ocrService,
              documentRectifyService: dependencies.documentRectifyService,
              scanFilterService: dependencies.scanFilterService,
              imagePickerService: dependencies.imagePickerService,
            );
          case AppRoutes.cropEdit:
            final args = _cropEditArgsFrom(settings, routeUri);
            if (args == null) {
              return _routeArgumentErrorPage(
                context,
                routeName: AppRoutes.cropEdit,
                expectedType: 'CropEditPageArgs 或 documentId/pageId',
              );
            }

            return CropEditPage(
              documentId: args.documentId,
              pageId: args.pageId,
              documentRepository: dependencies.documentRepository,
            );
          case AppRoutes.exportPdf:
            final args = settings.arguments;
            if (args is! ExportPageArgs) {
              return _routeArgumentErrorPage(
                context,
                routeName: AppRoutes.exportPdf,
                expectedType: 'ExportPageArgs',
              );
            }

            return ExportPage(
              documentId: args.documentId,
              documentRepository: dependencies.documentRepository,
              pdfExportService: dependencies.pdfExportService,
              exportFileActionService: dependencies.exportFileActionService,
            );
          default:
            return HomePage(
              documentRepository: dependencies.documentRepository,
            );
        }
      },
    );
  }

  CropEditPageArgs? _cropEditArgsFrom(
    RouteSettings settings,
    Uri? routeUri,
  ) {
    final args = settings.arguments;
    if (args is CropEditPageArgs) {
      return args;
    }

    final documentId = routeUri?.queryParameters['documentId'];
    final pageId = routeUri?.queryParameters['pageId'];
    if (documentId == null ||
        documentId.trim().isEmpty ||
        pageId == null ||
        pageId.trim().isEmpty) {
      return null;
    }

    return CropEditPageArgs(
      documentId: documentId,
      pageId: pageId,
    );
  }

  Widget _routeArgumentErrorPage(
    BuildContext context, {
    required String routeName,
    required String expectedType,
  }) {
    return ErrorPage(
      title: '页面打开失败',
      message: '路由 $routeName 缺少有效的 $expectedType 参数，请返回首页重新进入流程。',
      actionLabel: '返回首页',
      onAction: () => Navigator.pushNamedAndRemoveUntil(
        context,
        AppRoutes.home,
        (route) => false,
      ),
    );
  }
}
