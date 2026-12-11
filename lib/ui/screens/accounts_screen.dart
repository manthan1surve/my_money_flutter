import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/theme.dart';
import '../../providers/app_provider.dart';
import '../../models/models.dart';
import '../base/base_screen.dart';
import '../base/base_card.dart';
import '../base/ui_factory.dart';
import '../base/base_dialog.dart';
import '../base/micro_animations.dart';
import '../components/blur_button.dart';
import '../components/validation_dialog.dart';
import '../../core/currency_format.dart';

class AccountsScreen extends BaseScreen {
  const AccountsScreen({super.key});

  @override
  BaseScreenState<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends BaseScreenState<AccountsScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _balanceController = TextEditingController();

  final TextEditingController _personController = TextEditingController();
  final TextEditingController _debtAmountController = TextEditingController();
  final TextEditingController _debtNoteController = TextEditingController();

  bool _showLentAndOwed = false;
  String _debtType = 'lent';
  bool _showSettledDebts = false;
  bool _adjustAccountBalance = false;
  String? _selectedDebtAccountId;

  static final DateFormat _debtDateFormat = DateFormat('MMM d, yyyy');

  @override
  bool get hasOwnBackground => false;

  @override
  String? get screenTitle => _showLentAndOwed ? "Lent & Owed" : "Accounts";

  @override
  void dispose() {
    _nameController.dispose();
    _balanceController.dispose();
    _personController.dispose();
    _debtAmountController.dispose();
    _debtNoteController.dispose();
    super.dispose();
  }

  void _addAccount(AppProvider provider) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final name = _nameController.text.trim();
    final balanceText = _balanceController.text.trim();

    if (name.isEmpty && balanceText.isEmpty) {
      _showError('Account name and initial balance are required.');
      return;
    }
    if (name.isEmpty) {
      _showError('Account name is required.');
      return;
    }
    if (balanceText.isEmpty) {
      _showError('Initial balance is required.');
      return;
    }

    final balance = double.tryParse(balanceText);
    if (balance == null) {
      _showError('Initial balance must be a valid number.');
      return;
    }

    try {
      provider.addAccount(name, balance);
      _nameController.clear();
      _balanceController.clear();
      if (mounted) {
        showSuccessNotification(
          context,
          'Account "$name" Created',
        );
      }
    } catch (e) {
      if (mounted) _showError(e.toString());
    }
  }

  void _showError(String message) {
    showValidationDialog(context, message);
  }

  Widget _proxyDecorator(Widget child, int index, Animation<double> animation) {
    return AnimatedBuilder(
      animation: animation,
      builder: (BuildContext context, Widget? child) {
        final double animValue = Curves.easeOutQuart.transform(animation.value);
        final double scale = 1.0 + (animValue * 0.04);
        return Transform.scale(
          scale: scale,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(15),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.4 * animValue),
                  blurRadius: 15 * animValue,
                  spreadRadius: 2 * animValue,
                  offset: Offset(0, 8 * animValue),
                ),
              ],
            ),
            child: child,
          ),
        );
      },
      child: child,
    );
  }

  @override
  Widget buildBody(BuildContext context) {
    final accounts = context.select((AppProvider p) => p.accounts);
    final debts = context.select((AppProvider p) => p.debts);
    final currency = context.select((AppProvider p) => p.currency);

    final openDebtCount = debts.where((d) => !d.isSettled).length;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 120),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildModeSwitcher(openDebtCount),
          const SizedBox(height: 18),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, anim) {
              return FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.02),
                    end: Offset.zero,
                  ).animate(anim),
                  child: child,
                ),
              );
            },
            child: _showLentAndOwed
                ? Column(
                    key: const ValueKey('lent_owed_body'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: _buildLentAndOwedBody(context, debts, accounts, currency),
                  )
                : Column(
                    key: const ValueKey('accounts_body'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SolidCardWidget(
            borderRadius: 23.0,
            margin: const EdgeInsets.only(bottom: 30),
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Add New Account",
                  style: GoogleFonts.inter(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 15),
                _buildTextField("Account Name", _nameController, false),
                const SizedBox(height: 15),
                _buildTextField("Initial Balance", _balanceController, true),
                const SizedBox(height: 20),
                Center(
                  child: BlurButton(
                    text: "Add Account",
                    onPressed: () => _addAccount(context.read<AppProvider>()),
                  ),
                ),
              ],
            ),
          ),

          UIComponentFactory.buildSectionHeader(title: "Your Accounts"),
          const SizedBox(height: 15),

          if (accounts.isEmpty)
            UIComponentFactory.buildEmptyState(
              message: "No accounts found.",
              icon: Icons.account_balance_wallet_outlined,
            )
          else
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: accounts.length,
              proxyDecorator: _proxyDecorator,
              onReorderItem: (oldIndex, newIndex) {
                final provider = context.read<AppProvider>();
                final items = List<Account>.from(accounts);
                final item = items.removeAt(oldIndex);
                items.insert(newIndex, item);
                provider.updateAccountsOrder(items);
              },
              itemBuilder: (context, index) {
                final account = accounts[index];
                final isNegative = account.balance < 0;
                final formattedBalance = '${isNegative ? '-' : ''}${currency.symbol}${account.balance.abs().formatIndianCurrency()}';
                return RepaintBoundary(
                  key: ValueKey(account.id),
                  child: _AccountItemWidget(
                    key: ValueKey('acc_widget_${account.id}'),
                    account: account,
                    balance: formattedBalance,
                    isNegative: isNegative,
                    index: index,
                    onEdit: () => _showEditAccountDialog(account, context.read<AppProvider>()),
                    onDelete: () {
                      try {
                        context.read<AppProvider>().deleteAccount(account.id);
                        showSuccessNotification(
                          context,
                          'Account "${account.name}" Deleted',
                        );
                      } catch (e) {
                        _showError(e.toString());
                      }
                    },
                  ),
                );
              },
            ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildModeSwitcher(int openDebtCount) {
    return Container(
      height: 48,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFF0C1214).withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final pillWidth = constraints.maxWidth / 2;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
                left: _showLentAndOwed ? pillWidth : 0,
                top: 0,
                bottom: 0,
                width: pillWidth,
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(100),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.white.withValues(alpha: 0.18),
                        blurRadius: 10,
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _showLentAndOwed = false),
                      behavior: HitTestBehavior.opaque,
                      child: Center(
                        child: AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 240),
                          curve: Curves.easeOutCubic,
                          style: GoogleFonts.inter(
                            color: !_showLentAndOwed ? Colors.black : Colors.white70,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                          child: const Text('Accounts'),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _showLentAndOwed = true),
                      behavior: HitTestBehavior.opaque,
                      child: Center(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            AnimatedDefaultTextStyle(
                              duration: const Duration(milliseconds: 240),
                              curve: Curves.easeOutCubic,
                              style: GoogleFonts.inter(
                                color: _showLentAndOwed ? Colors.black : Colors.white70,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                              child: const Text('Lent & Owed'),
                            ),
                            if (openDebtCount > 0) ...[
                              const SizedBox(width: 6),
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 240),
                                curve: Curves.easeOutCubic,
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(
                                  color: _showLentAndOwed
                                      ? Colors.black.withValues(alpha: 0.12)
                                      : Colors.white.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(100),
                                ),
                                child: Text(
                                  '$openDebtCount',
                                  style: GoogleFonts.inter(
                                    color: _showLentAndOwed ? Colors.black : Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _buildLentAndOwedBody(
    BuildContext context,
    List<DebtModel> debts,
    List<Account> accounts,
    CurrencyModel currency,
  ) {
    final sym = currency.symbol;
    double totalLent = 0.0;
    double totalBorrowed = 0.0;
    for (final d in debts) {
      if (d.isSettled) continue;
      if (d.type == 'lent') {
        totalLent += d.remainingAmount;
      } else {
        totalBorrowed += d.remainingAmount;
      }
    }
    final netPosition = totalLent - totalBorrowed;

    final peopleGroups = _groupDebtsByPerson(debts);
    final recentPeople = peopleGroups.map((g) => g.displayName).take(6).toList();
    final visibleGroups = _showSettledDebts
        ? peopleGroups
        : peopleGroups.where((g) => g.hasOpenEntries).toList();

    final effectiveAccountId = (_selectedDebtAccountId != null &&
            accounts.any((a) => a.id == _selectedDebtAccountId))
        ? _selectedDebtAccountId!
        : (accounts.isNotEmpty ? accounts.first.id : '');

    return [
      // Summary Pill Row
      SolidCardWidget(
        borderRadius: 23.0,
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        child: Row(
          children: [
            Expanded(
              child: _buildDebtSummaryStat(
                label: 'To Receive',
                value: '$sym${totalLent.formatIndianCurrency()}',
                color: const Color(0xFF00FE06),
              ),
            ),
            Container(
              width: 1,
              height: 36,
              color: Colors.white.withValues(alpha: 0.1),
            ),
            Expanded(
              child: _buildDebtSummaryStat(
                label: 'You Owe',
                value: '$sym${totalBorrowed.formatIndianCurrency()}',
                color: const Color(0xFFFE0000),
              ),
            ),
            Container(
              width: 1,
              height: 36,
              color: Colors.white.withValues(alpha: 0.1),
            ),
            Expanded(
              child: _buildDebtSummaryStat(
                label: 'Net',
                value: '${netPosition < 0 ? '-' : ''}$sym${netPosition.abs().formatIndianCurrency()}',
                color: netPosition > 0
                    ? const Color(0xFF00FE06)
                    : (netPosition < 0 ? const Color(0xFFFE0000) : Colors.white),
              ),
            ),
          ],
        ),
      ),

      // Add Lent / Borrowed Card
      SolidCardWidget(
        borderRadius: 23.0,
        margin: const EdgeInsets.only(bottom: 24),
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Track Lent or Borrowed',
              style: GoogleFonts.inter(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _debtType = 'lent'),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      decoration: BoxDecoration(
                        color: _debtType == 'lent'
                            ? const Color(0xFF00FE06).withValues(alpha: 0.18)
                            : Colors.white.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(100),
                        border: Border.all(
                          color: _debtType == 'lent'
                              ? const Color(0xFF00FE06).withValues(alpha: 0.6)
                              : Colors.white.withValues(alpha: 0.1),
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        'I Lent',
                        style: GoogleFonts.inter(
                          color: _debtType == 'lent' ? const Color(0xFF00FE06) : Colors.white70,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _debtType = 'borrowed'),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      decoration: BoxDecoration(
                        color: _debtType == 'borrowed'
                            ? const Color(0xFFFE0000).withValues(alpha: 0.18)
                            : Colors.white.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(100),
                        border: Border.all(
                          color: _debtType == 'borrowed'
                              ? const Color(0xFFFE0000).withValues(alpha: 0.6)
                              : Colors.white.withValues(alpha: 0.1),
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        'I Borrowed',
                        style: GoogleFonts.inter(
                          color: _debtType == 'borrowed' ? const Color(0xFFFE0000) : Colors.white70,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _buildTextField("Person's Name (e.g. Rahul)", _personController, false),
            if (recentPeople.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: recentPeople.map((name) {
                  return GestureDetector(
                    onTap: () => _personController.text = name,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.07),
                        borderRadius: BorderRadius.circular(100),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                      ),
                      child: Text(
                        name,
                        style: const TextStyle(color: Colors.white70, fontSize: 11),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
            const SizedBox(height: 12),
            _buildTextField("Amount", _debtAmountController, true),
            const SizedBox(height: 12),
            _buildTextField("Note (optional)", _debtNoteController, false),
            if (accounts.isNotEmpty) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Update account balance',
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.75), fontSize: 13),
                    ),
                  ),
                  Switch.adaptive(
                    value: _adjustAccountBalance,
                    onChanged: (val) => setState(() => _adjustAccountBalance = val),
                    activeThumbColor: const Color(0xFF00FE06),
                  ),
                ],
              ),
              if (_adjustAccountBalance) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: accounts.map((acc) {
                    final selected = acc.id == effectiveAccountId;
                    return GestureDetector(
                      onTap: () => setState(() => _selectedDebtAccountId = acc.id),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: selected ? Colors.white : Colors.white.withValues(alpha: 0.07),
                          borderRadius: BorderRadius.circular(100),
                        ),
                        child: Text(
                          acc.name,
                          style: GoogleFonts.inter(
                            color: selected ? Colors.black : Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ],
            const SizedBox(height: 18),
            Center(
              child: BlurButton(
                text: _debtType == 'lent' ? "Add Lent Record" : "Add Borrowed Record",
                onPressed: () => _addDebtRecord(
                  context.read<AppProvider>(),
                  effectiveAccountId,
                ),
              ),
            ),
          ],
        ),
      ),

      Row(
        children: [
          Expanded(
            child: UIComponentFactory.buildSectionHeader(title: "People"),
          ),
          GestureDetector(
            onTap: () => setState(() => _showSettledDebts = !_showSettledDebts),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: _showSettledDebts ? Colors.white : Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(100),
              ),
              child: Text(
                _showSettledDebts ? 'Showing All' : 'Show Settled',
                style: GoogleFonts.inter(
                  color: _showSettledDebts ? Colors.black : Colors.white70,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),

      if (visibleGroups.isEmpty)
        UIComponentFactory.buildEmptyState(
          message: _showSettledDebts
              ? "No lent or borrowed records yet."
              : "No pending balances. Everyone is settled!",
          icon: Icons.handshake_outlined,
        )
      else
        ...visibleGroups.map((group) => _buildPersonDebtCard(context, group, accounts, sym)),
    ];
  }

  Widget _buildDebtSummaryStat({
    required String label,
    required String value,
    required Color color,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 11),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: GoogleFonts.inter(
              color: color,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _addDebtRecord(AppProvider provider, String accountId) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final person = _personController.text.trim();
    final amountText = _debtAmountController.text.trim();
    if (person.isEmpty) {
      _showError('Please enter the person\'s name.');
      return;
    }
    final amount = double.tryParse(amountText);
    if (amount == null || amount <= 0) {
      _showError('Please enter a valid positive amount.');
      return;
    }

    await provider.addDebt(
      personName: person,
      amount: amount,
      type: _debtType,
      accountId: accountId,
      note: _debtNoteController.text.trim(),
      adjustAccountBalance: _adjustAccountBalance,
    );

    _personController.clear();
    _debtAmountController.clear();
    _debtNoteController.clear();
    if (mounted) {
      showSuccessNotification(
        context,
        _debtType == 'lent' ? 'Lent to $person Recorded' : 'Borrowed from $person Recorded',
      );
    }
  }

  List<_PersonDebtGroup> _groupDebtsByPerson(List<DebtModel> debts) {
    final Map<String, _PersonDebtGroup> map = {};
    for (final d in debts) {
      final key = d.personName.trim().toLowerCase();
      if (key.isEmpty) continue;
      final group = map.putIfAbsent(key, () => _PersonDebtGroup(d.personName.trim()));
      group.entries.add(d);
      if (!d.isSettled) {
        if (d.type == 'lent') {
          group.lentRemaining += d.remainingAmount;
        } else {
          group.borrowedRemaining += d.remainingAmount;
        }
      }
    }
    final list = map.values.toList()
      ..sort((a, b) => b.netBalance.abs().compareTo(a.netBalance.abs()));
    return list;
  }

  Widget _buildPersonDebtCard(
    BuildContext context,
    _PersonDebtGroup group,
    List<Account> accounts,
    String sym,
  ) {
    final net = group.netBalance;
    final isSettled = !group.hasOpenEntries || net.abs() <= 0.009 && group.lentRemaining == 0 && group.borrowedRemaining == 0;
    final Color statusColor = isSettled
        ? Colors.white54
        : (net >= 0 ? const Color(0xFF00FE06) : const Color(0xFFFE0000));
    final String statusLabel = isSettled
        ? 'Settled'
        : (net > 0
            ? 'Owes you $sym${net.formatIndianCurrency()}'
            : (net < 0
                ? 'You owe $sym${net.abs().formatIndianCurrency()}'
                : 'Balanced (${group.entries.length})'));

    final initial = group.displayName.isNotEmpty
        ? group.displayName[0].toUpperCase()
        : '?';

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TactileScale(
        pressedScale: 0.98,
        onTap: () => _showPersonDebtDetailsDialog(context, group.displayName, accounts, sym),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF0C1214).withValues(alpha: 0.60),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                  border: Border.all(color: statusColor.withValues(alpha: 0.4)),
                ),
                alignment: Alignment.center,
                child: Text(
                  initial,
                  style: GoogleFonts.inter(
                    color: statusColor,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      group.displayName,
                      style: GoogleFonts.inter(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${group.entries.length} record${group.entries.length == 1 ? '' : 's'}',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.45),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(100),
                  border: Border.all(color: statusColor.withValues(alpha: 0.35)),
                ),
                child: Text(
                  statusLabel,
                  style: GoogleFonts.inter(
                    color: statusColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showPersonDebtDetailsDialog(
    BuildContext context,
    String personName,
    List<Account> accounts,
    String sym,
  ) {
    final provider = context.read<AppProvider>();
    final key = personName.trim().toLowerCase();

    showSmoothModalDialog(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final personDebts = provider.debts
                .where((d) => d.personName.trim().toLowerCase() == key)
                .toList()
              ..sort((a, b) {
                if (a.isSettled != b.isSettled) return a.isSettled ? 1 : -1;
                return b.date.compareTo(a.date);
              });

            double openLent = 0.0;
            double openBorrowed = 0.0;
            final openDebts = <DebtModel>[];
            for (final d in personDebts) {
              if (!d.isSettled) {
                openDebts.add(d);
                if (d.type == 'lent') {
                  openLent += d.remainingAmount;
                } else {
                  openBorrowed += d.remainingAmount;
                }
              }
            }
            final net = openLent - openBorrowed;
            final hasOpen = openDebts.isNotEmpty;
            final netColor = !hasOpen
                ? Colors.white54
                : (net >= 0 ? const Color(0xFF00FE06) : const Color(0xFFFE0000));
            final netLabel = !hasOpen
                ? 'All settled'
                : (net > 0
                    ? 'Owes you $sym${net.formatIndianCurrency()}'
                    : (net < 0
                        ? 'You owe $sym${net.abs().formatIndianCurrency()}'
                        : 'Balanced'));

            return GlassModalDialog(
              title: personName,
              scrollableContent: true,
              content: SizedBox(
                width: double.maxFinite,
                child: personDebts.isEmpty
                    ? const Text(
                        'No records remaining.',
                        style: TextStyle(color: Colors.white70),
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                            decoration: BoxDecoration(
                              color: netColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: netColor.withValues(alpha: 0.3)),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    netLabel,
                                    style: GoogleFonts.inter(
                                      color: netColor,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (openDebts.length > 1)
                                  TactileScale(
                                    pressedScale: 0.94,
                                    onTap: () async {
                                      for (final d in openDebts) {
                                        await provider.recordDebtPayment(
                                          d.id,
                                          d.remainingAmount,
                                          adjustAccountBalance: d.accountId.isNotEmpty,
                                        );
                                      }
                                      if (ctx.mounted) setDialogState(() {});
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF00FE06).withValues(alpha: 0.18),
                                        borderRadius: BorderRadius.circular(100),
                                        border: Border.all(
                                          color: const Color(0xFF00FE06).withValues(alpha: 0.45),
                                        ),
                                      ),
                                      child: Text(
                                        'Settle All',
                                        style: GoogleFonts.inter(
                                          color: const Color(0xFF00FE06),
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          ListView.separated(
                            shrinkWrap: true,
                            padding: EdgeInsets.zero,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: personDebts.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 10),
                            itemBuilder: (_, index) {
                              final d = personDebts[index];
                              final isLent = d.type == 'lent';
                              final color = d.isSettled
                                  ? Colors.white60
                                  : (isLent ? const Color(0xFF00FE06) : const Color(0xFFFE0000));
                              final dateLabel = _debtDateFormat.format(
                                DateTime.fromMillisecondsSinceEpoch(d.date),
                              );
                              final paidProgress = d.amount > 0
                                  ? (d.paidAmount / d.amount).clamp(0.0, 1.0)
                                  : 0.0;

                              return Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: d.isSettled ? 12 : 16,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: d.isSettled ? 0.04 : 0.07),
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: d.isSettled
                                        ? Colors.white.withValues(alpha: 0.08)
                                        : color.withValues(alpha: 0.25),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: color.withValues(alpha: 0.14),
                                            borderRadius: BorderRadius.circular(100),
                                          ),
                                          child: Text(
                                            d.isSettled
                                                ? 'SETTLED'
                                                : (isLent ? 'LENT' : 'BORROWED'),
                                            style: GoogleFonts.inter(
                                              color: color,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.bold,
                                              letterSpacing: 0.5,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Text(
                                          dateLabel,
                                          style: TextStyle(
                                            color: Colors.white.withValues(alpha: 0.55),
                                            fontSize: 13,
                                          ),
                                        ),
                                        const Spacer(),
                                        Text(
                                          d.isSettled
                                              ? '$sym${d.amount.formatIndianCurrency()}'
                                              : '$sym${d.remainingAmount.formatIndianCurrency()} left',
                                          style: GoogleFonts.inter(
                                            color: color,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        if (d.isSettled) ...[
                                          const SizedBox(width: 10),
                                          TactileScale(
                                            pressedScale: 0.88,
                                            onTap: () async {
                                              await provider.deleteDebt(d.id);
                                              if (ctx.mounted) setDialogState(() {});
                                            },
                                            child: Container(
                                              width: 38,
                                              height: 38,
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFFE0000).withValues(alpha: 0.14),
                                                shape: BoxShape.circle,
                                              ),
                                              child: const Icon(
                                                Icons.delete_outline_rounded,
                                                color: Color(0xFFFE0000),
                                                size: 19,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    if (d.note.isNotEmpty) ...[
                                      const SizedBox(height: 8),
                                      Text(
                                        d.note,
                                        style: TextStyle(
                                          color: Colors.white.withValues(alpha: 0.8),
                                          fontSize: 13.5,
                                        ),
                                      ),
                                    ],
                                    if (d.paidAmount > 0 && !d.isSettled) ...[
                                      const SizedBox(height: 10),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(100),
                                        child: LinearProgressIndicator(
                                          value: paidProgress,
                                          minHeight: 6,
                                          backgroundColor: Colors.white.withValues(alpha: 0.10),
                                          valueColor: AlwaysStoppedAnimation<Color>(color),
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        'Paid $sym${d.paidAmount.formatIndianCurrency()} of $sym${d.amount.formatIndianCurrency()}',
                                        style: TextStyle(
                                          color: Colors.white.withValues(alpha: 0.58),
                                          fontSize: 12.5,
                                        ),
                                      ),
                                    ],
                                    if (!d.isSettled) ...[
                                      const SizedBox(height: 16),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: _buildDebtActionPill(
                                              icon: Icons.payments_outlined,
                                              label: 'Pay Part',
                                              color: Colors.white,
                                              backgroundColor: Colors.white.withValues(alpha: 0.08),
                                              borderColor: Colors.white.withValues(alpha: 0.18),
                                              fontWeight: FontWeight.w600,
                                              onTap: () async {
                                                await _promptPartialPayment(context, provider, d, sym);
                                                if (ctx.mounted) setDialogState(() {});
                                              },
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: _buildDebtActionPill(
                                              icon: Icons.check_circle_outline_rounded,
                                              label: 'Settle',
                                              color: const Color(0xFF00FE06),
                                              backgroundColor: const Color(0xFF00FE06).withValues(alpha: 0.15),
                                              borderColor: const Color(0xFF00FE06).withValues(alpha: 0.45),
                                              fontWeight: FontWeight.w700,
                                              onTap: () async {
                                                await provider.recordDebtPayment(
                                                  d.id,
                                                  d.remainingAmount,
                                                  adjustAccountBalance: d.accountId.isNotEmpty,
                                                );
                                                if (ctx.mounted) setDialogState(() {});
                                              },
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: _buildDebtActionPill(
                                              icon: Icons.delete_outline_rounded,
                                              label: 'Delete',
                                              color: const Color(0xFFFE0000),
                                              backgroundColor: const Color(0xFFFE0000).withValues(alpha: 0.12),
                                              borderColor: const Color(0xFFFE0000).withValues(alpha: 0.30),
                                              fontWeight: FontWeight.w600,
                                              onTap: () async {
                                                await provider.deleteDebt(d.id);
                                                if (ctx.mounted) setDialogState(() {});
                                              },
                                            ),
                                          ),
                                          if (isLent) ...[
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: _buildDebtActionPill(
                                                icon: Icons.money_off_rounded,
                                                label: 'Bad Debt',
                                                color: const Color(0xFFFF9F0A),
                                                backgroundColor: const Color(0xFFFF9F0A).withValues(alpha: 0.14),
                                                borderColor: const Color(0xFFFF9F0A).withValues(alpha: 0.42),
                                                fontWeight: FontWeight.w700,
                                                onTap: () async {
                                                  final confirmed = await _confirmBadDebtWriteOff(
                                                    context,
                                                    provider,
                                                    d,
                                                    sym,
                                                  );
                                                  if (confirmed && ctx.mounted) {
                                                    setDialogState(() {});
                                                  }
                                                },
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              );
                            },
                          ),
                        ],
                      ),
              ),
              actions: [
                TactileScale(
                  pressedScale: 0.95,
                  onTap: () => Navigator.pop(dialogCtx),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 11),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(100),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
                    ),
                    child: Text(
                      'Close',
                      style: GoogleFonts.inter(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _promptPartialPayment(
    BuildContext context,
    AppProvider provider,
    DebtModel debt,
    String sym,
  ) async {
    await showSmoothModalDialog(
      context: context,
      builder: (_) => _PartialPaymentDialog(
        debt: debt,
        currencySymbol: sym,
        onSave: (val) => provider.recordDebtPayment(
          debt.id,
          val,
          adjustAccountBalance: debt.accountId.isNotEmpty,
        ),
        onInvalid: () => _showError('Enter a valid amount.'),
      ),
    );
  }

  Widget _buildDebtActionPill({
    required IconData icon,
    required String label,
    required Color color,
    required Color backgroundColor,
    required Color borderColor,
    required FontWeight fontWeight,
    required VoidCallback onTap,
  }) {
    return TactileScale(
      pressedScale: 0.96,
      onTap: onTap,
      child: Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(100),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 17),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  color: color,
                  fontSize: 13.5,
                  fontWeight: fontWeight,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<bool> _confirmBadDebtWriteOff(
    BuildContext context,
    AppProvider provider,
    DebtModel debt,
    String sym,
  ) async {
    bool confirmed = false;
    await showSmoothModalDialog(
      context: context,
      builder: (ctx) => GlassModalDialog(
        title: 'Write Off as Bad Debt?',
        content: Text(
          'Mark the remaining $sym${debt.remainingAmount.formatIndianCurrency()} from ${debt.personName} as settled and log a Bad Debt expense entry.\n\nYour account balances will not be changed.',
          style: GoogleFonts.inter(
            color: Colors.white.withValues(alpha: 0.8),
            fontSize: 14,
            height: 1.45,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(color: Colors.white70),
            ),
          ),
          TextButton(
            onPressed: () async {
              confirmed = true;
              await provider.writeOffBadDebt(debt.id);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: Text(
              'Write Off',
              style: GoogleFonts.inter(
                color: const Color(0xFFFF9F0A),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
    return confirmed;
  }

  Widget _buildTextField(String hint, TextEditingController controller, bool isNumber) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(14.0),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: TextField(
        controller: controller,
        keyboardType: isNumber ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
        textAlign: TextAlign.center,
        style: GoogleFonts.inter(color: Colors.white),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: GoogleFonts.inter(color: Colors.white.withValues(alpha: 0.3)),
          contentPadding: const EdgeInsets.all(15),
          border: InputBorder.none,
        ),
      ),
    );
  }

  void _showEditAccountDialog(Account account, AppProvider provider) {
    final TextEditingController nameCtrl = TextEditingController(text: account.name);
    final TextEditingController balanceCtrl = TextEditingController(text: account.balance.toString());

    showSmoothModalDialog(
      context: context,
      builder: (context) {
        return GlassModalDialog(
          title: 'Edit Account',
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildTextField("Account Name", nameCtrl, false),
              const SizedBox(height: 15),
              _buildTextField("Balance", balanceCtrl, true),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('Cancel', style: GoogleFonts.inter(color: Colors.white70)),
            ),
            TextButton(
              onPressed: () async {
                FocusManager.instance.primaryFocus?.unfocus();
                final name = nameCtrl.text.trim();
                final balanceText = balanceCtrl.text.trim();
                if (name.isEmpty || balanceText.isEmpty) {
                  _showError('Name and balance cannot be empty.');
                  return;
                }
                final balance = double.tryParse(balanceText);
                if (balance == null) {
                  _showError('Invalid balance amount.');
                  return;
                }

                try {
                  provider.updateAccount(account.id, name, balance);
                  if (context.mounted) {
                    Navigator.pop(context);
                    showSuccessNotification(
                      context,
                      'Account "$name" Updated',
                    );
                  }
                } catch (e) {
                  _showError(e.toString());
                }
              },
              child: Text('Save', style: GoogleFonts.inter(color: Colors.white)),
            ),
          ],
        );
      },
    );
  }

}

/// Account list item widget extending OO BaseListItemWidget.
class _AccountItemWidget extends StatefulWidget {
  final Account account;
  final String balance;
  final bool isNegative;
  final int index;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _AccountItemWidget({
    super.key,
    required this.account,
    required this.balance,
    required this.isNegative,
    required this.index,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  State<_AccountItemWidget> createState() => _AccountItemWidgetState();
}

class _AccountItemWidgetState extends State<_AccountItemWidget>
    with SingleTickerProviderStateMixin {
  static final TextStyle _nameStyle = GoogleFonts.inter(
    color: Colors.white,
    fontSize: 16,
    fontWeight: FontWeight.bold,
  );
  static final TextStyle _balanceStyle = GoogleFonts.inter(
    color: Colors.black,
    fontSize: 13,
    fontWeight: FontWeight.w600,
  );
  static final TextStyle _removeStyle = GoogleFonts.inter(
    color: Colors.white,
    fontWeight: FontWeight.bold,
  );

  bool _isDeleteRevealed = false;
  bool _isDismissing = false;

  late final AnimationController _revealController;
  late final Animation<Offset> _slideAnim;
  late final Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    _revealController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
      reverseDuration: const Duration(milliseconds: 200),
    );
    final curved = CurvedAnimation(
      parent: _revealController,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _slideAnim = Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(-0.22, 0),
    ).animate(curved);
    _fadeAnim = curved;
  }

  @override
  void dispose() {
    _revealController.dispose();
    super.dispose();
  }

  void _toggleDeleteReveal() {
    setState(() {
      _isDeleteRevealed = !_isDeleteRevealed;
    });
    if (_isDeleteRevealed) {
      _revealController.forward();
    } else {
      _revealController.reverse();
    }
  }

  void _handleRemove() async {
    if (!_isDeleteRevealed || _isDismissing) return;
    setState(() {
      _isDismissing = true;
    });
    await Future.delayed(const Duration(milliseconds: 280));
    if (mounted) {
      widget.onDelete();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSlide(
      offset: _isDismissing ? const Offset(-1.3, 0) : Offset.zero,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeInOutCubic,
      child: AnimatedOpacity(
        opacity: _isDismissing ? 0.0 : 1.0,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeIn,
        child: Stack(
          alignment: Alignment.centerRight,
          children: [
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              child: IgnorePointer(
                ignoring: !_isDeleteRevealed,
                child: FadeTransition(
                  opacity: _fadeAnim,
                  child: TactileScale(
                    pressedScale: 0.92,
                    onTap: _handleRemove,
                    child: Container(
                      width: 125,
                      padding: const EdgeInsets.only(left: 28, right: 18),
                      margin: const EdgeInsets.symmetric(vertical: 4.0),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFE0000),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      alignment: Alignment.centerRight,
                      child: Text('Remove', style: _removeStyle),
                    ),
                  ),
                ),
              ),
            ),
            SlideTransition(
              position: _slideAnim,
              child: RepaintBoundary(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4.0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.all(16.0),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0C1214).withValues(alpha: 0.60),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
                      ),
                      child: Row(
                        children: [
                          ReorderableDragStartListener(
                            index: widget.index,
                            child: Icon(
                              Icons.drag_handle,
                              color: Colors.white.withValues(alpha: 0.3),
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              widget.account.name,
                              style: _nameStyle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ConstrainedBox(
                                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.35),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8.5),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    widget.balance,
                                    style: _balanceStyle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              TactileScale(
                                pressedScale: 0.88,
                                onTap: widget.onEdit,
                                child: Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.05),
                                    shape: BoxShape.circle,
                                  ),
                                  alignment: Alignment.center,
                                  child: Image.asset(
                                    'assets/edit1.png',
                                    color: Colors.white70,
                                    width: 18,
                                    height: 18,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              TactileScale(
                                pressedScale: 0.88,
                                onTap: _toggleDeleteReveal,
                                child: Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: _isDeleteRevealed
                                        ? const Color(0xFFFE0000).withValues(alpha: 0.2)
                                        : Colors.white.withValues(alpha: 0.05),
                                    shape: BoxShape.circle,
                                  ),
                                  alignment: Alignment.center,
                                  child: Icon(
                                    _isDeleteRevealed ? Icons.arrow_forward_ios : Icons.close,
                                    color: _isDeleteRevealed ? const Color(0xFFFE0000) : Colors.white70,
                                    size: 18,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PersonDebtGroup {
  final String displayName;
  final List<DebtModel> entries = [];
  double lentRemaining = 0.0;
  double borrowedRemaining = 0.0;

  _PersonDebtGroup(this.displayName);

  double get netBalance => lentRemaining - borrowedRemaining;
  bool get hasOpenEntries => entries.any((e) => !e.isSettled);
}

class _PartialPaymentDialog extends StatefulWidget {
  final DebtModel debt;
  final String currencySymbol;
  final Future<void> Function(double amount) onSave;
  final VoidCallback onInvalid;

  const _PartialPaymentDialog({
    required this.debt,
    required this.currencySymbol,
    required this.onSave,
    required this.onInvalid,
  });

  @override
  State<_PartialPaymentDialog> createState() => _PartialPaymentDialogState();
}

class _PartialPaymentDialogState extends State<_PartialPaymentDialog> {
  final TextEditingController _amountController = TextEditingController();

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GlassModalDialog(
      title: 'Record Payment',
      scrollableContent: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Remaining: ${widget.currencySymbol}${widget.debt.remainingAmount.formatIndianCurrency()}',
            style: const TextStyle(color: Colors.white70, fontSize: 13),
          ),
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(14.0),
              border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
            ),
            child: TextField(
              controller: _amountController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'Payment amount',
                hintStyle: GoogleFonts.inter(color: Colors.white.withValues(alpha: 0.3)),
                contentPadding: const EdgeInsets.all(15),
                border: InputBorder.none,
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Cancel', style: GoogleFonts.inter(color: Colors.white70)),
        ),
        TextButton(
          onPressed: () async {
            final val = double.tryParse(_amountController.text.trim());
            if (val == null || val <= 0) {
              widget.onInvalid();
              return;
            }
            await widget.onSave(val);
            if (context.mounted) Navigator.pop(context);
          },
          child: Text('Save', style: GoogleFonts.inter(color: Colors.white)),
        ),
      ],
    );
  }
}
