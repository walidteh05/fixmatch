import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fixmatch/app/theme/app_theme.dart';
import 'package:fixmatch/core/widgets/app_button.dart';
import 'package:fixmatch/core/widgets/app_state_widgets.dart';
import 'package:fixmatch/core/widgets/app_status_badge.dart';
import 'package:fixmatch/core/widgets/app_text_field.dart';

void main() {
  Widget app(Widget child) => MaterialApp(
    theme: AppTheme.lightTheme,
    home: Scaffold(body: child),
  );

  group('AppButton', () {
    testWidgets('renders and invokes a primary action', (tester) async {
      var pressed = false;
      await tester.pumpWidget(
        app(AppButton(label: 'Continue', onPressed: () => pressed = true)),
      );

      await tester.tap(find.text('Continue'));
      expect(pressed, isTrue);
      expect(find.byType(FilledButton), findsOneWidget);
    });

    testWidgets('secondary loading state disables the action', (tester) async {
      var pressed = false;
      await tester.pumpWidget(
        app(
          AppButton(
            label: 'Save',
            variant: AppButtonVariant.secondary,
            isLoading: true,
            onPressed: () => pressed = true,
          ),
        ),
      );

      expect(find.byType(OutlinedButton), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.byType(OutlinedButton));
      expect(pressed, isFalse);
    });
  });

  testWidgets('AppTextField exposes caller validation and input', (
    tester,
  ) async {
    final controller = TextEditingController();
    await tester.pumpWidget(
      app(
        AppTextField(
          controller: controller,
          label: 'Email',
          hint: 'name@example.com',
          prefixIcon: const Icon(Icons.email_outlined),
        ),
      ),
    );

    await tester.enterText(find.byType(TextFormField), 'user@example.com');
    expect(controller.text, 'user@example.com');
    expect(find.text('Email'), findsOneWidget);
    expect(find.byIcon(Icons.email_outlined), findsOneWidget);
    controller.dispose();
  });

  testWidgets('AppStatusBadge renders semantic status text', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      app(
        const AppStatusBadge(
          label: 'Completed',
          tone: AppStatusTone.success,
          icon: Icons.check_circle_outline,
        ),
      ),
    );

    expect(find.text('Completed'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
    expect(find.bySemanticsLabel('Completed'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('loading, empty and error states expose their actions', (
    tester,
  ) async {
    var emptyAction = false;
    var retryAction = false;

    await tester.pumpWidget(app(const AppLoadingState(message: 'Loading')));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Loading'), findsOneWidget);

    await tester.pumpWidget(
      app(
        AppEmptyState(
          title: 'No bookings',
          message: 'Your bookings will appear here.',
          actionLabel: 'Browse',
          onAction: () => emptyAction = true,
        ),
      ),
    );
    await tester.tap(find.text('Browse'));
    expect(emptyAction, isTrue);

    await tester.pumpWidget(
      app(
        AppErrorState(
          title: 'Could not load',
          message: 'Try again in a moment.',
          onRetry: () => retryAction = true,
        ),
      ),
    );
    await tester.tap(find.text('Try again'));
    expect(retryAction, isTrue);
  });
}
