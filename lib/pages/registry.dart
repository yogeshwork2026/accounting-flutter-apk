// Which Flutter screen draws each page of the menu, and which form each Create menu entry opens.
import 'package:flutter/widgets.dart';
import 'common.dart';
import '../ui/theme.dart' show isPhone;
import 'dashboard.dart';
import 'categories.dart';
import 'stock.dart';
import 'parties.dart';
import 'activity.dart';
import 'doc.dart';
import 'challans.dart';
import 'daybook.dart';
import 'purchases.dart';
import 'payments.dart';
import 'expenses.dart';
import 'transfers.dart';
import 'reports_more.dart';
import 'extra_pages.dart';
import 'bank_details.dart';
import 'books.dart';
import 'admin_pages.dart';
import 'assistant.dart';
import 'approvals.dart';
import 'pending_actions.dart';
import 'entry_tabs.dart';
import 'capital.dart';
import 'order_chat.dart';
import '../ui/widgets.dart';
export 'common.dart' show PageArgs;

typedef PageBuilder = Widget Function(PageArgs a);

final Map<String, PageBuilder> _views = {
  'Dashboard': (a) => DashboardPage(a),
  // round 45: a Manager's changes waiting for the Admin; the Dashboard's Pending Actions
  'Approvals': (a) => ApprovalsPage(a),
  'Pending Actions': (a) => PendingActionsPage(a),
  'Capital': (a) => CapitalPage(a), // round 72: Dashboard › Capital card
  // round 81: Dashboard › Pending Orders / SPH Orders group chats
  'Pending Orders': (a) => OrderChatPage(a, grp: 'pending'),
  'SPH Orders': (a) => OrderChatPage(a, grp: 'sph'),
  // round 25: the AI Assistant (same backend as the website)
  'AI Assistant': (a) => AssistantPage(a),
  'Categories': (a) => CategoriesPage(a),
  'Products & Stocks': (a) => StockPage(a),
  'Products': (a) => StockPage(a),
  'Stock': (a) => StockPage(a),
  'Customers': (a) => PartiesPage(a, kind: 'Debtor'),
  'Suppliers': (a) => PartiesPage(a, kind: 'Creditor'),
  'Activity Log': (a) => ActivityPage(a),
  // round 46: Pending approval / Approved / Deleted tabs (entry_tabs.dart) around the page's own list
  'Quotations': (a) => EntryTabs(module: 'quote', nav: a.nav, approved: QuotationsPage(a)),
  'Challans': (a) => Builder(builder: (ctx) => isPhone(ctx) ? ChallanList(nav: a.nav) : AppCard(title: 'Challans', ic: 'Receipt', child: ChallanList(nav: a.nav))),
  // round 14: Sale without challan entries, kept apart from challans; the admin approves them here
  'Sales': (a) => Builder(builder: (ctx) => isPhone(ctx) ? ChallanList(nav: a.nav, sales: true) : AppCard(title: 'Sales (without challan)', ic: 'IndianRupee', child: ChallanList(nav: a.nav, sales: true))),
  'Day Book': (a) => DayBookPage(a),
  'Purchases': (a) => PurchasesPage(a),
  'Customer Payments': (a) => EntryTabs(module: 'receipt', nav: a.nav, approved: CustomerPaymentsPage(a)),
  'Supplier Payments': (a) => EntryTabs(module: 'payment', nav: a.nav, approved: SupplierPaymentsPage(a)),
  'Opening Balance': (a) => OpeningBalancePage(a),
  // round 39: one design for Expense, Income, Transfer and General Entry (Transactions / Categories)
  'Expenses': (a) => EntryTabs(module: 'expense', nav: a.nav, approved: BookPage(a, kind: 'Expense')),
  'Incomes': (a) => EntryTabs(module: 'income', nav: a.nav, approved: BookPage(a, kind: 'Income')),
  'Transfer': (a) => EntryTabs(module: 'transfer', nav: a.nav, approved: BookPage(a, kind: 'Transfer')),
  'General Entry': (a) => EntryTabs(module: 'general', nav: a.nav, approved: BookPage(a, kind: 'General')),
  'Vouchers': (a) => VouchersPage(a),
  'Challan Report': (a) => ChallanReportPage(a),
  'GST Summary': (a) => GstSummaryPage(a),
  'Debtors & Creditors': (a) => DebtorsCreditorsPage(a),
  'Reports': (a) => ReportsPage(a),
  'Sales Register': (a) => SalesRegisterPage(a),
  'Ledger': (a) => LedgerPage(a),
  'Receivables': (a) => ReceivablesPage(a),
  'Bank Details': (a) => BankDetailsPage(a),
  'Users': (a) => UsersPage(a),
  'Settings': (a) => SettingsPage(a),
};

PageBuilder? pageView(String page) => _views[page];

/// Create menu → opens the form (full page; inside the shell on desktop so the header and sidebar stay)
void Function()? createForm(String k) => switch (k) {
      'sale' || 'quote' || 'challan' => () => openDoc(k),
      'purchase' => () => openPurchaseForm(),
      'receipt' => () => openModal((ctx) => AppCard(title: 'New receipt', ic: 'ArrowDownLeft', child: ReceiptForm(done: () => Navigator.of(ctx).pop())), title: 'New receipt', page: true, wide: true),
      'payment' => () => openModal((ctx) => AppCard(title: 'New payment', ic: 'ArrowUpRight', child: PaymentForm(done: () => Navigator.of(ctx).pop())), title: 'New payment', page: true, wide: true),
      'general' => () => openModal((ctx) => const GeneralCreate(), title: 'Expense / income / transfer', page: true),
      'party' => () => openModal((ctx) => AppCard(title: 'New general entry', ic: 'Repeat', child: GeneralEntryForm(onSaved: (_) => Navigator.of(ctx).pop())), title: 'General entry (party to party)', page: true, wide: true),
      // round 100: Ctrl + T – the bank / cash transfer form on its own (also inside Expense / income / transfer)
      'transfer' => () => openModal((ctx) => AppCard(title: 'New transfer', ic: 'Repeat', child: TransferForm(onSaved: () => Navigator.of(ctx).pop(), onCancel: () => Navigator.of(ctx).pop())), title: 'New transfer', page: true, wide: true),
      _ => null,
    };
