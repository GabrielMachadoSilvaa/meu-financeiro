import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/category_icons.dart';
import '../../core/widgets/finance_widgets.dart';
import '../../core/widgets/form_fields.dart';
import '../../data/db_errors.dart';
import '../../data/finance_store.dart';
import '../../domain/models/entities.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/snapshot.dart';

int _usage(FinanceSnapshot s, String id) =>
    s.entries.where((e) => e.categoryId == id).length +
    s.recurrences.where((r) => r.categoryId == id).length +
    s.budgets.where((b) => b.categoryId == id).length;

/// Categorias de receitas e despesas (padrão + personalizadas).
class CategoriesPage extends ConsumerWidget {
  const CategoriesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(financeStoreProvider).value;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Categorias'),
          bottom: const TabBar(tabs: [Tab(text: 'Despesas'), Tab(text: 'Receitas')]),
        ),
        floatingActionButton: Builder(
          builder: (ctx) => FloatingActionButton.extended(
            onPressed: () {
              final kind = DefaultTabController.of(ctx).index == 0 ? CategoryKind.expense : CategoryKind.income;
              showAdaptiveForm<void>(context, builder: (_) => _CategoryForm(kind: kind));
            },
            icon: const Icon(Icons.add_rounded),
            label: const Text('Nova categoria'),
          ),
        ),
        body: snapshot == null
            ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
            : TabBarView(
                children: [
                  _CategoryList(snapshot: snapshot, kind: CategoryKind.expense),
                  _CategoryList(snapshot: snapshot, kind: CategoryKind.income),
                ],
              ),
      ),
    );
  }
}

class _CategoryList extends StatelessWidget {
  const _CategoryList({required this.snapshot, required this.kind});

  final FinanceSnapshot snapshot;
  final CategoryKind kind;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = snapshot.categories.where((c) => c.kind == kind).toList()
      ..sort((a, b) => a.isArchived == b.isArchived ? 0 : (a.isArchived ? 1 : -1));
    if (items.isEmpty) return const EmptyHint(text: 'Nenhuma categoria.');
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        Card(
          child: Column(
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) const Divider(),
                ListTile(
                  leading: Icon(categoryIcon(items[i].icon)),
                  title: Text(
                    items[i].name,
                    style: items[i].isArchived ? TextStyle(color: theme.colorScheme.onSurfaceVariant) : null,
                  ),
                  subtitle: Text([
                    '${_usage(snapshot, items[i].id)} uso(s)',
                    if (items[i].isArchived) 'arquivada',
                  ].join(' · ')),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => showAdaptiveForm<void>(
                    context,
                    builder: (_) => _CategoryForm(kind: kind, category: items[i]),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _CategoryForm extends ConsumerStatefulWidget {
  const _CategoryForm({required this.kind, this.category});

  final CategoryKind kind;
  final Category? category;

  @override
  ConsumerState<_CategoryForm> createState() => _CategoryFormState();
}

class _CategoryFormState extends ConsumerState<_CategoryForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.category?.name ?? '');
  late String _icon = widget.category?.icon ?? 'more_horiz';
  late bool _archived = widget.category?.isArchived ?? false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final c = widget.category;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(financeStoreProvider.notifier).saveCategory(Category(
            id: c?.id ?? FinanceStore.newId(),
            kind: widget.kind,
            name: _name.text.trim(),
            icon: _icon,
            color: c?.color,
            isArchived: _archived,
            sortOrder: c?.sortOrder ?? 100,
          ));
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = dbErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final c = widget.category!;
    final snapshot = ref.read(financeStoreProvider).value;
    final uses = snapshot == null ? 0 : _usage(snapshot, c.id);
    if (uses > 0) {
      setState(() => _error = 'Esta categoria está em $uses lançamento(s)/regra(s). '
          'Para tirá-la das listas, marque "Arquivada" e salve.');
      return;
    }
    final ok = await confirmDialog(
      context,
      title: 'Excluir categoria?',
      message: '"${c.name}" será excluída definitivamente.',
      confirmLabel: 'Excluir',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(financeStoreProvider.notifier).deleteCategory(c.id);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = dbErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final editing = widget.category != null;
    return Form(
      key: _form,
      child: FormSheet(
        title: editing ? 'Editar categoria' : 'Nova categoria de ${widget.kind.label.toLowerCase()}',
        busy: _busy,
        error: _error,
        onSave: _save,
        extraAction: editing
            ? TextButton.icon(
                onPressed: _busy ? null : _delete,
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('Excluir'),
              )
            : null,
        children: [
          TextFormField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Nome'),
            textCapitalization: TextCapitalization.sentences,
            maxLength: 40,
            validator: (v) => (v ?? '').trim().isEmpty ? 'Informe o nome.' : null,
          ),
          Text('Ícone', style: theme.textTheme.bodySmall),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final entry in kCategoryIcons.entries)
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => setState(() => _icon = entry.key),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: _icon == entry.key ? theme.colorScheme.onSurface : theme.colorScheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      entry.value,
                      size: 20,
                      color: _icon == entry.key ? theme.colorScheme.surface : theme.colorScheme.onSurface,
                    ),
                  ),
                ),
            ],
          ),
          if (editing)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Arquivada'),
              subtitle: const Text('Não aparece para novos lançamentos; o histórico continua.'),
              value: _archived,
              onChanged: (v) => setState(() => _archived = v),
            ),
        ],
      ),
    );
  }
}
