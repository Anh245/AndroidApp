import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:expense_manager/core/api.dart';
import 'package:expense_manager/core/theme.dart';
import 'package:expense_manager/screens/finance_screen.dart';
import 'package:expense_manager/screens/editors.dart';

const categories = [
  {'id': 'food', 'name': 'Ăn uống', 'kind': 'expense', 'color': '#BEF264'},
];
const wallets = [
  {
    'id': 'cash',
    'name': 'Tiền mặt',
    'type': 'cash',
    'openingBalance': '1000000',
    'balance': '28680699935',
  },
  {
    'id': 'bank',
    'name': 'Ngân hàng',
    'type': 'bank',
    'openingBalance': '0',
    'balance': '250000',
  },
];
Api financeApi(List<http.Request> requests) => Api(
  client: MockClient((req) async {
    requests.add(req);
    dynamic data;
    if (req.method != 'GET') {
      data = {'id': 'new', 'created': 0};
    } else if (req.url.path.endsWith('/wallets')) {
      data = wallets;
    } else if (req.url.path.endsWith('/transfers')) {
      data = [
        {
          'id': 'move',
          'fromName': 'Tiền mặt',
          'toName': 'Ngân hàng',
          'amount': '250000',
          'occurredOn': '2026-11-08',
          'note': 'Chuyển nội bộ',
        },
      ];
    } else if (req.url.path.endsWith('/recurring')) {
      data = [
        {
          'id': 'r',
          'categoryId': 'food',
          'walletId': 'cash',
          'kind': 'expense',
          'amount': '3500000',
          'note': 'Tiền nhà',
          'categoryName': 'Ăn uống',
          'walletName': 'Tiền mặt',
          'paymentMethod': 'cash',
          'frequency': 'monthly',
          'nextOn': '2026-12-01',
          'endOn': null,
          'enabled': true,
        },
      ];
    } else if (req.url.path.endsWith('/reports/export')) {
      data = {
        'filename': 'test.csv',
        'content': '\uFEFFNgày,Số tiền\r\n2026-11-08,65000',
      };
    } else {
      data = {
        'income': '30000700000',
        'expense': '1320000065',
        'balance': '28680699935',
        'count': 3,
        'previous': {
          'from': '2026-10-01',
          'to': '2026-10-31',
          'income': '0',
          'expense': '1200000000',
          'balance': '-1200000000',
          'count': 1,
        },
        'byCategory': [
          {'name': 'Ăn uống', 'color': '#BEF264', 'amount': '1320000065'},
        ],
        'items': [],
      };
    }
    return http.Response.bytes(utf8.encode(jsonEncode(data)), 200);
  }),
);

Future<void> mount(
  WidgetTester tester,
  Widget screen, {
  double scale = 1,
}) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: expenseTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: screen,
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets('wallets, recurring and reports fit at scale=$scale', (
      tester,
    ) async {
      final requests = <http.Request>[];
      final api = financeApi(requests);
      await mount(
        tester,
        FinanceScreen(api: api, categories: categories),
        scale: scale,
      );
      for (final tab in ['Ví', 'Định kỳ', 'Báo cáo']) {
        if (tab != 'Ví') {
          await tester.tap(find.text(tab));
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.drag(find.byType(ListView).first, const Offset(0, -1200));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      await mount(
        tester,
        WalletForm(api: api, wallet: wallets.first),
        scale: scale,
      );
      expect(tester.takeException(), isNull);
      await mount(
        tester,
        TransferForm(api: api, wallets: wallets),
        scale: scale,
      );
      expect(tester.takeException(), isNull);
      await mount(
        tester,
        TransactionEditor(api: api, categories: categories, recurring: true),
        scale: scale,
      );
      await tester.drag(
        find.byType(SingleChildScrollView).first,
        const Offset(0, -2000),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      api.close();
    });
  }
  testWidgets('wallet creation persists opening balance', (tester) async {
    final requests = <http.Request>[];
    final api = financeApi(requests);
    await mount(tester, WalletForm(api: api));
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Tên ví'),
      'Ví du lịch',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Số dư đầu kỳ'),
      '-50000',
    );
    await tester.ensureVisible(find.text('Lưu ví'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu ví'));
    await tester.pumpAndSettle();
    final save = requests.singleWhere(
      (r) => r.url.path.endsWith('/wallets') && r.method == 'POST',
    );
    expect(jsonDecode(save.body), {
      'name': 'Ví du lịch',
      'type': 'cash',
      'openingBalance': -50000,
    });
    api.close();
  });
  testWidgets('report export sends the selected range and saves a CSV', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final api = financeApi(requests);
    MethodCall? saved;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('expense_manager/files'),
      (call) async {
        saved = call;
        return true;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('expense_manager/files'),
        null,
      ),
    );
    await mount(tester, FinanceScreen(api: api, categories: categories));
    await tester.tap(find.text('Báo cáo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xuất CSV'));
    await tester.pumpAndSettle();
    final range = requests
        .lastWhere((r) => r.url.path.endsWith('/reports/range'))
        .url
        .queryParameters;
    expect(
      requests
          .lastWhere((r) => r.url.path.endsWith('/reports/export'))
          .url
          .queryParameters,
      range,
    );
    expect(saved?.method, 'saveCsv');
    expect((saved?.arguments as Map)['filename'], 'test.csv');
    await tester.pumpWidget(const SizedBox());
    api.close();
  });
  testWidgets('transaction editor sends the selected wallet', (tester) async {
    final requests = <http.Request>[];
    final api = financeApi(requests);
    await mount(
      tester,
      TransactionEditor(
        api: api,
        categories: categories,
        entry: const {
          'id': 'tx',
          'categoryId': 'food',
          'walletId': 'bank',
          'amount': '65000',
          'note': 'Ăn trưa',
          'occurredOn': '2026-11-08',
          'kind': 'expense',
          'paymentMethod': 'cash',
        },
      ),
    );
    await tester.ensureVisible(find.text('Lưu giao dịch'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu giao dịch'));
    await tester.pumpAndSettle();
    expect(
      jsonDecode(
        requests.singleWhere((r) => r.method == 'PUT').body,
      )['walletId'],
      'bank',
    );
    api.close();
  });
  testWidgets('transfer rejects the same wallet then submits both wallet ids', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final api = financeApi(requests);
    await mount(tester, TransferForm(api: api, wallets: wallets));
    await tester.tap(
      find.widgetWithText(DropdownButtonFormField<String>, 'Từ ví'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tiền mặt').last);
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(DropdownButtonFormField<String>, 'Đến ví'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tiền mặt').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Số tiền chuyển'),
      '50000',
    );
    await tester.ensureVisible(find.text('Xác nhận chuyển tiền'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận chuyển tiền'));
    await tester.pumpAndSettle();
    expect(find.text('Chọn hai ví khác nhau'), findsOneWidget);
    expect(requests.where((r) => r.method == 'POST'), isEmpty);
    await tester.ensureVisible(
      find.widgetWithText(DropdownButtonFormField<String>, 'Đến ví'),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(DropdownButtonFormField<String>, 'Đến ví'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ngân hàng').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Xác nhận chuyển tiền'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận chuyển tiền'));
    await tester.pumpAndSettle();
    final body = jsonDecode(
      requests.singleWhere((r) => r.url.path.endsWith('/transfers')).body,
    );
    expect(body['fromWalletId'], 'cash');
    expect(body['toWalletId'], 'bank');
    expect(body['amount'], 50000);
    api.close();
  });
  testWidgets(
    'recurring editor updates the schedule instead of creating a one-off transaction',
    (tester) async {
      final requests = <http.Request>[];
      final api = financeApi(requests);
      await mount(
        tester,
        TransactionEditor(
          api: api,
          categories: categories,
          recurring: true,
          entry: const {
            'id': 'r',
            'categoryId': 'food',
            'walletId': 'bank',
            'kind': 'expense',
            'amount': '3500000',
            'note': 'Tiền nhà',
            'paymentMethod': 'bank',
            'frequency': 'monthly',
            'nextOn': '2026-12-31',
            'endOn': '2027-12-31',
          },
        ),
      );
      await tester.ensureVisible(find.text('Lưu lịch định kỳ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lưu lịch định kỳ'));
      await tester.pumpAndSettle();
      final request = requests.singleWhere((r) => r.method == 'PUT');
      expect(request.url.path.endsWith('/recurring/r'), isTrue);
      final body = jsonDecode(request.body);
      expect(body['frequency'], 'monthly');
      expect(body['nextOn'], '2026-12-31');
      expect(body['endOn'], '2027-12-31');
      expect(body.containsKey('occurredOn'), isFalse);
      expect(body['walletId'], 'bank');
      api.close();
    },
  );
}
