// Which Flutter screen draws each page of the menu, and which form each Create menu entry opens.
import 'package:flutter/widgets.dart';
import 'common.dart';
import '../app/ctl.dart' show store;
import '../ui/theme.dart' show isPhone;
import 'dashboard.dart';
import 'categories.dart';
import 'stock.dart';
import 'parties.dart';
import 'activity.dart';
import 'challan_activity.dart';
import 'doc.dart';
import 'challans.dart';
import 'daybook.dart';
import 'today_sales.dart';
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
import 'party_rates.dart';
import 'stock_journal.dart';
import '../ui/widgets.dart';
export 'common.dart' show PageArgs;

typedef PageBuilder = Widget Function(PageArgs a);

final Map<String, PageBuilder> _views = {
  'Dashboard': (a) => DashboardPage(a),
  // round 45: a Manager's changes waiting for the Admin; the Dashboard's Pending Actions
  'Approvals': (a) => ApprovalsPage(a),
  'Pending Actions': (a) => PendingActionsPage(a),
  'Capital': (a) => CapitalPage(a), // round 72: Dashboard › Capital card
  // round 134: left menu › Net Profit – the Profit & Loss of Reports (the Dashboard card is gone)
  'Net Profit': (a) => ReportsPage(PageArgs(nav: {'tab': 'pl', ...?a.nav})),
  // round 81: Dashboard › Pending Orders / SPH Orders group chats
  'Pending Orders': (a) => OrderChatPage(a, grp: 'pending'),
  'SPH Orders': (a) => OrderChatPage(a, grp: 'sph'),
  'Receipt Chat': (a) => OrderChatPage(a, grp: 'receipt'), // round 183
  // round 25: the AI Assistant (same backend as the website)
  'AI Assistant': (a) => AssistantPage(a),
  'Categories': (a) => CategoriesPage(a),
  'Products & Stocks': (a) => StockPage(a),
  'Products': (a) => StockPage(a),
  'Stock': (a) => StockPage(a),
  'Party-Wise Product Rates': (a) => PartyRatesPage(a), // round 156
  'Stock Journal': (a) => StockJournalPage(a), // round 169: Alt + F7
  'Customers': (a) => PartiesPage(a, kind: 'Debtor'),
  'Suppliers': (a) => PartiesPage(a, kind: 'Creditor'),
  'Activity Log': (a) => ActivityPage(a),
  'WhatsApp Activity': (a) => WaActivityPage(a), // round 131
  // round 46: Pending approval / Approved / Deleted tabs (entry_tabs.dart) around the page's own list
  'Quotations': (a) => EntryTabs(module: 'quote', nav: a.nav, approved: QuotationsPage(a)),
  'Challans': (a) => Builder(builder: (ctx) => isPhone(ctx) ? ChallanList(nav: a.nav) : AppCard(title: 'Challans', ic: 'Receipt', child: ChallanList(nav: a.nav))),
  // round 14: Sale without challan entries, kept apart from challans; the admin approves them here
  'Sales': (a) => Builder(builder: (ctx) => isPhone(ctx) ? ChallanList(nav: a.nav, sales: true) : AppCard(title: 'Sales (without challan)', ic: 'IndianRupee', child: ChallanList(nav: a.nav, sales: true))),
  'Day Book': (a) => DayBookPage(a),
  "Today's Sales": (a) => TodaySalesPage(a), // round 170: Dashboard › Today's Sales card
  'Purchases': (a) => PurchasesPage(a),
  'Customer Payments': (a) => EntryTabs(module: 'receipt', nav: a.nav, approved: CustomerPaymentsPage(a)),
  'Supplier Payments': (a) => EntryTabs(module: 'payment', nav: a.nav, approved: SupplierPaymentsPage(a)),
  // round 120: every opening entry (not the whole book)
  'Opening Balance': (a) => NeedsRows(load: () => store.need(ob: true), builder: (_) => OpeningBalancePage(a)),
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

/// round 116: pages that work without the whole book (their figures come from their own server APIs; names and
/// dropdowns from the masters). Every other page shows its own small loader until the whole book is in.
const bookFree = {
  'Dashboard', 'Debtors & Creditors', 'Sales Register', 'Day Book', "Today's Sales", 'Activity Log', 'WhatsApp Activity', 'Pending Orders', 'SPH Orders', 'Receipt Chat',
  'Capital', 'GST Summary', 'Challan Report', 'Users',
  // round 117: the server sends each row with the figures the phone used to work out from the whole book
  'Challans', 'Sales', 'Purchases', 'Customer Payments', 'Supplier Payments', 'Expenses', 'Incomes', 'Transfer',
  'General Entry', 'Customers', 'Suppliers', 'Products & Stocks', 'Products', 'Stock', 'Quotations', 'Vouchers',
  'Ledger', 'Receivables', 'Reports', 'Net Profit', 'Categories', 'Pending Actions', 'Approvals',
  // round 120: balances of Cash and banks come with the masters; Opening Balance loads its opening entries itself
  'Opening Balance', 'Bank Details', 'Settings', 'AI Assistant',
  'Stock Journal', // round 169: its rows come from /api/stock-journals, the stock from the server's totals
};

PageBuilder? pageView(String page) {
  final v = _views[page];
  if (v == null || bookFree.contains(page)) return v;
  return (a) => NeedsBook(builder: (_) => v(a));
}

/// Create menu → opens the form (full page; inside the shell on desktop so the header and sidebar stay)
void Function()? createForm(String k) {
  // round 119 / 120: every form loads the rows it works on itself (the party, supplier or entry picked on it) – none
  // needs the whole book
  return _createForm(k);
}

void Function()? _createForm(String k) => switch (k) {
      'sale' || 'quote' || 'challan' => () => openDoc(k),
      'purchase' => () => openPurchaseForm(),
      'receipt' => () => openModal((ctx) => AppCard(title: 'New receipt', ic: 'ArrowDownLeft', child: ReceiptForm(done: () => Navigator.of(ctx).pop())), title: 'New receipt', page: true, wide: true),
      'payment' => () => openModal((ctx) => AppCard(title: 'New payment', ic: 'ArrowUpRight', child: PaymentForm(done: () => Navigator.of(ctx).pop())), title: 'New payment', page: true, wide: true),
      'general' => () => openModal((ctx) => const GeneralCreate(), title: 'Expense / income / transfer', page: true),
      'party' => () => openModal((ctx) => AppCard(title: 'New general entry', ic: 'Repeat', child: GeneralEntryForm(onSaved: (_) => Navigator.of(ctx).pop())), title: 'General entry (party to party)', page: true, wide: true),
      // round 100: Ctrl + T – the bank / cash transfer form on its own (also inside Expense / income / transfer)
      'transfer' => () => openModal((ctx) => AppCard(title: 'New transfer', ic: 'Repeat', child: TransferForm(onSaved: () => Navigator.of(ctx).pop(), onCancel: () => Navigator.of(ctx).pop())), title: 'New transfer', page: true, wide: true),
      'fixed' => () => openFixedAssetForm(), // round 169: Create › Fixed asset
      // round 169: Alt + F7 – Stock Journal
      'stockjournal' => () => openStockJournal(),
      _ => null,
    };
