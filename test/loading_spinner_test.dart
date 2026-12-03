import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_money_flutter/ui/components/loading_spinner.dart';

void main() {
  testWidgets('LoadingSpinner completes current cycle before calling onFinishComplete', (tester) async {
    bool finished = false;
    bool isFinishing = false;

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            return Scaffold(
              body: Column(
                children: [
                  LoadingSpinner(
                    isFinishing: isFinishing,
                    onFinishComplete: () => finished = true,
                  ),
                  TextButton(
                    onPressed: () => setState(() => isFinishing = true),
                    child: const Text('Finish'),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );

    // Let spinner run for 300ms (mid-cycle)
    await tester.pump(const Duration(milliseconds: 300));
    expect(finished, isFalse);

    // Trigger finishing
    await tester.tap(find.text('Finish'));
    await tester.pump();

    // Should still be finishing (not immediately stopped at 100ms)
    await tester.pump(const Duration(milliseconds: 100));
    expect(finished, isFalse);

    // After remaining cycle completes (~700ms+), callback fires
    await tester.pumpAndSettle();
    expect(finished, isTrue);
  });
}
