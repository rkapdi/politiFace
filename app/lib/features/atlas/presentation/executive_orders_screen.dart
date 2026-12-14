// lib/features/atlas/presentation/executive_orders_screen.dart
//
// Executive orders reference: every EO of the current
// administration from the Federal Register, searchable, each opening in
// the app's own reader (which links on to the official document).
// Read-only civic reference;
// titles are the government's own, presented without commentary.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../pulse/domain/order_document.dart';
import '../../pulse/presentation/order_reader_screen.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../data/atlas_reference_loader.dart';

class ExecutiveOrdersScreen extends ConsumerStatefulWidget {
  const ExecutiveOrdersScreen({super.key});

  @override
  ConsumerState<ExecutiveOrdersScreen> createState() =>
      _ExecutiveOrdersScreenState();
}

class _ExecutiveOrdersScreenState extends ConsumerState<ExecutiveOrdersScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final reference = ref.watch(atlasReferenceProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Executive orders')),
      body: reference.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) =>
            const Center(child: Text('Could not load executive orders.')),
        data: (data) {
          final q = _query.trim().toLowerCase();
          final orders = q.isEmpty
              ? data.orders
              : [
                  for (final o in data.orders)
                    if (o.title.toLowerCase().contains(q) ||
                        'eo ${o.number}'.contains(q) ||
                        '${o.number}'.contains(q))
                      o,
                ];
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  PfSpace.page,
                  PfSpace.sm,
                  PfSpace.page,
                  PfSpace.sm,
                ),
                child: TextField(
                  onChanged: (v) => setState(() => _query = v),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search_rounded),
                    hintText: 'Search by title or number',
                  ),
                ),
              ),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: PfSpace.page + 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${orders.length} of ${data.orders.length} orders'
                        '${data.ordersUpdated == null ? '' : ' · from the Federal Register, updated ${data.ordersUpdated}'}',
                        style:
                            theme.textTheme.bodySmall?.copyWith(color: c.ink3),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(
                    PfSpace.page,
                    PfSpace.md,
                    PfSpace.page,
                    PfSpace.xxl,
                  ),
                  itemCount: orders.length,
                  itemBuilder: (context, i) => _OrderTile(order: orders[i]),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _OrderTile extends StatelessWidget {
  const _OrderTile({required this.order});

  final ExecutiveOrder order;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: PfSpace.sm),
      child: Semantics(
        button: true,
        child: PfPanel(
          radius: PfRadius.lg,
          padding: const EdgeInsets.all(PfSpace.lg),
          onTap: () => _showDetail(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PfEyebrow('EO ${order.number} · ${order.signingDate}'),
              const SizedBox(height: PfSpace.xs),
              Text(
                order.title,
                style: theme.textTheme.bodyLarge
                    ?.copyWith(fontWeight: FontWeight.w600, height: 1.3),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Opens the order in the app's own reader. An order whose address is
  /// not a Federal Register page (none today) opens the official record.
  void _showDetail(BuildContext context) {
    if (orderTextUri(order.url) == null) {
      launchUrl(Uri.parse(order.url), mode: LaunchMode.externalApplication);
      return;
    }
    context.push(
      '/pulse/order',
      extra: OrderReaderArgs(
        title: order.title,
        url: order.url,
        number: order.number,
        president: order.president,
        signingDate: order.signingDate,
        abstractText: order.abstractText,
      ),
    );
  }
}
