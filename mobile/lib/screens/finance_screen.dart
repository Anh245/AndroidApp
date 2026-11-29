import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../core/export_file.dart';
import '../widgets/summary_view.dart';
import 'editors.dart';

typedef FinanceItem = Map<String, dynamic>;

class FinanceScreen extends StatefulWidget {
  final Api api;
  final List<FinanceItem> categories;
  const FinanceScreen({super.key, required this.api, required this.categories});
  @override
  State<FinanceScreen> createState() => _FinanceScreenState();
}

class _FinanceScreenState extends State<FinanceScreen> {
  int tab = 0, generation = 0;
  bool loading = true, busy = false;
  String? error;
  List<FinanceItem> wallets = [], transfers = [], recurring = [];
  FinanceItem report = {};
  late DateTimeRange range;
  @override
  void initState() {
    super.initState();
    final today = DateTime.now();
    range = DateTimeRange(
      start: DateTime(today.year, today.month),
      end: DateTime(today.year, today.month, today.day),
    );
    load();
  }

  Map<String, String> get rangeQuery => {
    'from': dateKey(range.start),
    'to': dateKey(range.end),
  };
  Future<void> load() async {
    final current = ++generation;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      if (tab == 2) {
        final data = await widget.api.request(
          'GET',
          '/reports/range',
          query: rangeQuery,
        );
        if (!mounted || current != generation) return;
        setState(() => report = Map<String, dynamic>.from(data));
      } else {
        if (tab == 1) await widget.api.request('POST', '/recurring/run');
        final paths = tab == 0
            ? ['/wallets', '/transfers']
            : ['/wallets', '/recurring'];
        final data = await Future.wait(
          paths.map((path) => widget.api.request('GET', path)),
        );
        if (!mounted || current != generation) return;
        setState(() {
          wallets = List<FinanceItem>.from(data[0]);
          if (tab == 0) {
            transfers = List<FinanceItem>.from(data[1]);
          } else {
            recurring = List<FinanceItem>.from(data[1]);
          }
        });
      }
      if (mounted && current == generation) setState(() => loading = false);
    } catch (e) {
      if (mounted && current == generation) {
        setState(() {
          error = e.toString();
          loading = false;
        });
      }
    }
  }

  Future<void> open(Widget screen) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => screen),
    );
    if (changed == true && mounted) await load();
  }

  Future<void> mutate(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? confirm,
  }) async {
    if (busy) return;
    if (confirm != null && (!await confirmDelete(context, confirm) || !mounted)) {
      return;
    }
    setState(() => busy = true);
    try {
      await widget.api.request(method, path, body: body);
      if (mounted) await load();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> export() async {
    setState(() => busy = true);
    try {
      final data = await widget.api.request(
        'GET',
        '/reports/export',
        query: rangeQuery,
      );
      final saved = await saveExport(data['filename'], data['content']);
      if (mounted && saved) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Đã xuất CSV. Có thể mở bằng Excel.')),
        );
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Tài chính'),
      actions: [
        IconButton(
          tooltip: 'Tải lại',
          onPressed: loading || busy ? null : load,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppLayout.contentWidth),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < 3; i++)
                      ChoiceChip(
                        label: Text(['Ví', 'Định kỳ', 'Báo cáo'][i]),
                        selected: tab == i,
                        onSelected: busy
                            ? null
                            : (_) {
                                setState(() => tab = i);
                                load();
                              },
                      ),
                  ],
                ),
              ),
              Expanded(
                child: loading
                    ? const Center(child: CircularProgressIndicator())
                    : error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(error!),
                              TextButton(
                                onPressed: load,
                                child: const Text('Thử lại'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: load,
                        child: ListView(
                          padding: const EdgeInsets.all(16),
                          children: tab == 0
                              ? walletWidgets()
                              : tab == 1
                              ? recurringWidgets()
                              : reportWidgets(),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    ),
    bottomNavigationBar: loading || error != null
        ? null
        : SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton.icon(
                onPressed: busy
                    ? null
                    : () {
                        if (tab == 2) {
                          export();
                        } else if (tab == 1) {
                          open(
                            TransactionEditor(
                              api: widget.api,
                              categories: widget.categories,
                              recurring: true,
                            ),
                          );
                        } else {
                          open(WalletForm(api: widget.api));
                        }
                      },
                icon: Icon(tab == 2 ? Icons.download : Icons.add),
                label: Text(
                  busy
                      ? 'Đang xử lý…'
                      : ['Tạo ví', 'Tạo giao dịch định kỳ', 'Xuất CSV'][tab],
                ),
              ),
            ),
          ),
  );
  List<Widget> walletWidgets() {
    final c = Theme.of(context).colorScheme;
    final total = wallets.fold<int>(
      0,
      (sum, w) => sum + amountOf(w['balance']),
    );
    return [
      _Panel(
        title: 'Tổng số dư các ví',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              money(total),
              style: Theme.of(
                context,
              ).textTheme.headlineMedium?.copyWith(color: c.primary),
            ),
            const Text(
              'Tính đến hôm nay, gồm số dư đầu kỳ. Giao dịch chưa gán ví và giao dịch tương lai không được tính.',
            ),
          ],
        ),
      ),
      if (wallets.isEmpty)
        const EmptyState(
          title: 'Chưa có ví',
          message:
              'Tạo ví tiền mặt hoặc tài khoản ngân hàng để theo dõi số dư.',
          icon: Icons.account_balance_wallet_outlined,
        ),
      for (final wallet in wallets)
        Card(
          child: ListTile(
            leading: Icon(
              wallet['type'] == 'bank'
                  ? Icons.account_balance_outlined
                  : Icons.account_balance_wallet_outlined,
              color: c.primary,
            ),
            title: Text(wallet['name']),
            subtitle: Text(
              '${money(wallet['balance'])}\nSố dư đầu kỳ: ${money(wallet['openingBalance'])}',
            ),
            isThreeLine: true,
            onTap: busy
                ? null
                : () => open(WalletForm(api: widget.api, wallet: wallet)),
            trailing: PopupMenuButton<String>(
              tooltip: 'Thao tác ví',
              enabled: !busy,
              onSelected: (action) {
                if (action == 'edit') {
                  open(WalletForm(api: widget.api, wallet: wallet));
                } else {
                  mutate(
                    'DELETE',
                    '/wallets/${wallet['id']}',
                    confirm: 'ví này',
                  );
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Sửa')),
                PopupMenuItem(value: 'delete', child: Text('Xóa')),
              ],
            ),
          ),
        ),
      if (wallets.length >= 2)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: OutlinedButton.icon(
            onPressed: busy
                ? null
                : () => open(TransferForm(api: widget.api, wallets: wallets)),
            icon: const Icon(Icons.swap_horiz),
            label: const Text('Chuyển tiền giữa ví'),
          ),
        ),
      const SizedBox(height: 16),
      Text(
        'Lịch sử chuyển tiền',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const Text(
        '100 lần gần nhất. Chuyển tiền không được tính là khoản thu hoặc khoản chi.',
      ),
      for (final transfer in transfers)
        Card(
          child: ListTile(
            title: Text('${transfer['fromName']} → ${transfer['toName']}'),
            subtitle: Text(
              '${money(transfer['amount'])} · ${displayDate(transfer['occurredOn'])}\n${transfer['note']}',
            ),
            trailing: IconButton(
              tooltip: 'Xóa chuyển tiền',
              onPressed: busy
                  ? null
                  : () => mutate(
                      'DELETE',
                      '/transfers/${transfer['id']}',
                      confirm:
                          'lần chuyển tiền này (số dư hai ví sẽ được tính lại)',
                    ),
              icon: const Icon(Icons.delete_outline),
            ),
          ),
        ),
    ];
  }

  List<Widget> recurringWidgets() => [
    const _Panel(
      title: 'Tự động ghi nhận khi đến hạn',
      child: Text(
        'Máy chủ kiểm tra mỗi phút và ghi nhận bù khi khởi động lại. Tạm dừng lịch để ngừng tạo khoản mới. Xóa lịch không xóa giao dịch đã tạo.',
      ),
    ),
    if (recurring.isEmpty)
      const EmptyState(
        title: 'Chưa có lịch định kỳ',
        message: 'Tạo lịch cho tiền nhà, lương hoặc phí dịch vụ.',
        icon: Icons.event_repeat,
      ),
    for (final rule in recurring)
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                rule['note'].toString().isEmpty
                    ? rule['categoryName']
                    : rule['note'],
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                '${rule['kind'] == 'income' ? '+' : '−'}${money(rule['amount'])}',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: rule['kind'] == 'income'
                      ? Theme.of(context).colorScheme.tertiary
                      : Theme.of(context).colorScheme.secondary,
                ),
              ),
              Text(
                '${rule['categoryName']} · ${rule['walletName'] ?? 'Chưa gán ví'}',
              ),
              Text(
                '${{'daily': 'Hằng ngày', 'weekly': 'Hằng tuần', 'monthly': 'Hằng tháng'}[rule['frequency']]} · Kỳ tiếp: ${displayDate(rule['nextOn'])}',
              ),
              if (rule['endOn'] != null)
                Text('Kết thúc: ${displayDate(rule['endOn'])}'),
              TextButton.icon(
                onPressed: busy
                    ? null
                    : () => open(
                        TransactionEditor(
                          api: widget.api,
                          categories: widget.categories,
                          recurring: true,
                          entry: rule,
                        ),
                      ),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Sửa lịch'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(rule['enabled'] ? 'Đang hoạt động' : 'Đã dừng'),
                value: rule['enabled'],
                onChanged: busy
                    ? null
                    : (enabled) => mutate(
                        'PATCH',
                        '/recurring/${rule['id']}',
                        body: {'enabled': enabled},
                      ),
              ),
              TextButton.icon(
                onPressed: busy
                    ? null
                    : () => mutate(
                        'DELETE',
                        '/recurring/${rule['id']}',
                        confirm: 'lịch định kỳ này',
                      ),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Xóa lịch'),
              ),
            ],
          ),
        ),
      ),
  ];
  List<Widget> reportWidgets() {
    final prior = Map<String, dynamic>.from(report['previous']);
    final expense = amountOf(report['expense']);
    final difference = expense - amountOf(prior['expense']);
    return [
      OutlinedButton.icon(
        onPressed: busy
            ? null
            : () async {
                final selected = await showDateRangePicker(
                  context: context,
                  initialDateRange: range,
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2099, 12, 31),
                  helpText: 'Khoảng báo cáo (tối đa 2 năm)',
                );
                if (selected != null && mounted) {
                  setState(() => range = selected);
                  load();
                }
              },
        icon: const Icon(Icons.date_range),
        label: Text(
          '${displayDate(dateKey(range.start))} – ${displayDate(dateKey(range.end))}',
        ),
      ),
      const SizedBox(height: 16),
      _Panel(
        title: 'Thu – chi trong kỳ',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Thu nhập: ${money(report['income'])}'),
            Text('Chi tiêu: ${money(expense)}'),
            Text(
              'Chênh lệch: ${money(report['balance'])}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text(
              '${report['count']} giao dịch · Không bao gồm chuyển tiền giữa ví',
            ),
          ],
        ),
      ),
      _Panel(
        title: 'So với kỳ trước cùng độ dài',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${displayDate(prior['from'])} – ${displayDate(prior['to'])}'),
            Text('Chi tiêu kỳ trước: ${money(prior['expense'])}'),
            Text(
              difference == 0
                  ? 'Chi tiêu không thay đổi'
                  : '${difference > 0 ? 'Tăng' : 'Giảm'} ${money(difference.abs())} chi tiêu',
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      Text('Chi theo danh mục', style: Theme.of(context).textTheme.titleMedium),
      for (final item in List<FinanceItem>.from(report['byCategory']))
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('${item['name']} · ${money(item['amount'])}'),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: expense == 0
                      ? 0
                      : (amountOf(item['amount']) / expense).clamp(0, 1),
                  color: categoryColor(item['color']),
                ),
              ],
            ),
          ),
        ),
      if (report['count'] == 0)
        const EmptyState(
          title: 'Chưa có giao dịch trong kỳ',
          message: 'Thử chọn khoảng thời gian khác.',
        ),
      const SizedBox(height: 16),
      const Text(
        'Xuất CSV gồm toàn bộ giao dịch trong kỳ, tên ví và ghi chú. Có thể mở tệp bằng Excel.',
      ),
    ];
  }
}

class _Panel extends StatelessWidget {
  final String title;
  final Widget child;
  const _Panel({required this.title, required this.child});
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          child,
        ],
      ),
    ),
  );
}

class WalletForm extends StatefulWidget {
  final Api api;
  final FinanceItem? wallet;
  const WalletForm({super.key, required this.api, this.wallet});
  @override
  State<WalletForm> createState() => _WalletFormState();
}

class _WalletFormState extends State<WalletForm> {
  final form = GlobalKey<FormState>();
  late final TextEditingController name, balance;
  late String type;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    name = TextEditingController(text: widget.wallet?['name'] ?? '');
    balance = TextEditingController(
      text: widget.wallet?['openingBalance'] ?? '0',
    );
    type = widget.wallet?['type'] ?? 'cash';
  }

  @override
  void dispose() {
    name.dispose();
    balance.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      await widget.api.request(
        widget.wallet == null ? 'POST' : 'PUT',
        widget.wallet == null ? '/wallets' : '/wallets/${widget.wallet!['id']}',
        body: {
          'name': name.text.trim(),
          'type': type,
          'openingBalance': int.parse(balance.text),
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _FormPage(
    title: widget.wallet == null ? 'Tạo ví' : 'Sửa ví',
    form: form,
    children: [
      TextFormField(
        controller: name,
        maxLength: 60,
        decoration: const InputDecoration(labelText: 'Tên ví'),
        validator: (value) =>
            (value?.trim().isEmpty ?? true) ? 'Nhập tên ví' : null,
      ),
      const SizedBox(height: 16),
      DropdownButtonFormField<String>(
        initialValue: type,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Loại ví'),
        items: const [
          DropdownMenuItem(value: 'cash', child: Text('Tiền mặt')),
          DropdownMenuItem(value: 'bank', child: Text('Ngân hàng')),
          DropdownMenuItem(value: 'other', child: Text('Khác')),
        ],
        onChanged: busy ? null : (value) => setState(() => type = value!),
      ),
      const SizedBox(height: 16),
      TextFormField(
        controller: balance,
        keyboardType: const TextInputType.numberWithOptions(signed: true),
        decoration: const InputDecoration(
          labelText: 'Số dư đầu kỳ',
          suffixText: 'VND',
        ),
        validator: (value) {
          final amount = int.tryParse(value ?? '');
          return amount == null || amount.abs() > 1000000000000
              ? 'Nhập số nguyên trong khoảng ±1.000 tỷ'
              : null;
        },
      ),
      const SizedBox(height: 16),
      const Text(
        'Số dư hiện tại = số dư đầu kỳ + khoản thu − khoản chi + tiền chuyển đến − tiền chuyển đi. Sửa số dư đầu kỳ sẽ tính lại số dư ví.',
      ),
      const SizedBox(height: 24),
      FilledButton(
        onPressed: busy ? null : save,
        child: Text(busy ? 'Đang lưu…' : 'Lưu ví'),
      ),
    ],
  );
}

class TransferForm extends StatefulWidget {
  final Api api;
  final List<FinanceItem> wallets;
  const TransferForm({super.key, required this.api, required this.wallets});
  @override
  State<TransferForm> createState() => _TransferFormState();
}

class _TransferFormState extends State<TransferForm> {
  final form = GlobalKey<FormState>();
  final amount = TextEditingController(), note = TextEditingController();
  String? from, to;
  DateTime date = DateTime.now();
  bool busy = false;
  @override
  void dispose() {
    amount.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      await widget.api.request(
        'POST',
        '/transfers',
        body: {
          'fromWalletId': from,
          'toWalletId': to,
          'amount': int.parse(amount.text),
          'occurredOn': dateKey(date),
          'note': note.text.trim(),
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _FormPage(
    title: 'Chuyển tiền giữa ví',
    form: form,
    children: [
      for (final source in [true, false]) ...[
        DropdownButtonFormField<String>(
          initialValue: source ? from : to,
          isExpanded: true,
          decoration: InputDecoration(labelText: source ? 'Từ ví' : 'Đến ví'),
          items: widget.wallets
              .map(
                (wallet) => DropdownMenuItem<String>(
                  value: wallet['id'],
                  child: Text(wallet['name']),
                ),
              )
              .toList(),
          validator: (value) => value == null
              ? 'Chọn ví'
              : !source && value == from
              ? 'Chọn hai ví khác nhau'
              : null,
          onChanged: busy
              ? null
              : (value) => setState(() {
                  if (source) {
                    from = value;
                  } else {
                    to = value;
                  }
                }),
        ),
        const SizedBox(height: 16),
      ],
      TextFormField(
        controller: amount,
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(
          labelText: 'Số tiền chuyển',
          suffixText: 'VND',
        ),
        validator: validateAmount,
      ),
      const SizedBox(height: 16),
      OutlinedButton.icon(
        onPressed: busy
            ? null
            : () async {
                final selected = await showDatePicker(
                  context: context,
                  initialDate: date,
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2099, 12, 31),
                );
                if (selected != null && mounted) {
                  setState(() => date = selected);
                }
              },
        icon: const Icon(Icons.calendar_month),
        label: Text(displayDate(dateKey(date))),
      ),
      const SizedBox(height: 16),
      TextFormField(
        controller: note,
        maxLength: 500,
        decoration: const InputDecoration(labelText: 'Ghi chú'),
      ),
      const SizedBox(height: 16),
      const Text(
        'Chuyển tiền chỉ thay đổi số dư hai ví, không tăng thu nhập hoặc chi tiêu.',
      ),
      const SizedBox(height: 24),
      FilledButton(
        onPressed: busy ? null : save,
        child: Text(busy ? 'Đang xử lý…' : 'Xác nhận chuyển tiền'),
      ),
    ],
  );
}

class _FormPage extends StatelessWidget {
  final String title;
  final GlobalKey<FormState> form;
  final List<Widget> children;
  const _FormPage({
    required this.title,
    required this.form,
    required this.children,
  });
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppLayout.editorWidth),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
