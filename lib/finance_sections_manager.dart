import 'package:flutter/material.dart';
import 'finance_section.dart';

const _sectionGold = Color(0xFFD6AD55);
const _sectionPanel = Color(0xFF1B1B1B);

class FinanceSectionsManager extends StatefulWidget {
  const FinanceSectionsManager({
    super.key,
    required this.initialSections,
    required this.onSave,
  });

  final List<FinanceSection> initialSections;
  final Future<void> Function(List<FinanceSection> sections) onSave;

  @override
  State<FinanceSectionsManager> createState() => _FinanceSectionsManagerState();
}

class _FinanceSectionsManagerState extends State<FinanceSectionsManager> {
  late List<FinanceSection> _sections;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _sections = List<FinanceSection>.of(widget.initialSections);
  }

  void _reorder(int oldIndex, int newIndex) {
    setState(() {
      if (newIndex > oldIndex) newIndex--;
      final section = _sections.removeAt(oldIndex);
      _sections.insert(newIndex, section);
    });
  }

  Future<void> _addSection() => _editSection();

  Future<void> _editSection([int? index]) async {
    final current = index == null ? null : _sections[index];
    final result = await showDialog<FinanceSection>(
      context: context,
      builder: (_) => _FinanceSectionEditorDialog(
        current: current,
        existingSections: _sections,
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      if (index == null) {
        _sections.add(result);
      } else {
        _sections[index] = result;
      }
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.onSave(List<FinanceSection>.unmodifiable(_sections));
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ذخیره بخش‌ها انجام نشد: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: _sectionPanel,
      title: const Text('مدیریت بخش‌های مالی'),
      content: SizedBox(
        width: 360,
        height: 390,
        child: Column(
          children: [
            Row(
              children: [
                const Expanded(child: Text('بخش‌ها را بسازید، ویرایش یا مرتب کنید.', style: TextStyle(fontSize: 11, color: Colors.white60))),
                TextButton.icon(
                  key: const ValueKey('add-finance-section'),
                  onPressed: _saving ? null : _addSection,
                  icon: const Icon(Icons.add, size: 17),
                  label: const Text('بخش جدید'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ReorderableListView.builder(
                buildDefaultDragHandles: false,
                itemCount: _sections.length,
                onReorder: _saving ? (_, __) {} : _reorder,
                itemBuilder: (context, index) {
                  final section = _sections[index];
                  return ListTile(
                    key: ValueKey(section.id),
                    dense: true,
                    leading: CircleAvatar(
                      radius: 18,
                      backgroundColor: _sectionGold.withOpacity(.12),
                      child: Icon(financeSectionIcon(section.iconKey), color: _sectionGold, size: 19),
                    ),
                    title: Text(section.name, style: const TextStyle(fontSize: 13)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          key: ValueKey('edit-${section.id}'),
                          tooltip: 'ویرایش ${section.name}',
                          onPressed: _saving ? null : () => _editSection(index),
                          icon: const Icon(Icons.edit_outlined, size: 18, color: _sectionGold),
                        ),
                        ReorderableDragStartListener(
                          index: index,
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Icon(Icons.drag_handle, key: ValueKey('drag-${section.id}'), color: Colors.white54),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(), child: const Text('انصراف')),
        FilledButton(
          key: const ValueKey('save-finance-sections'),
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('ذخیره'),
        ),
      ],
    );
  }
}

class _FinanceSectionEditorDialog extends StatefulWidget {
  const _FinanceSectionEditorDialog({
    required this.current,
    required this.existingSections,
  });

  final FinanceSection? current;
  final List<FinanceSection> existingSections;

  @override
  State<_FinanceSectionEditorDialog> createState() => _FinanceSectionEditorDialogState();
}

class _FinanceSectionEditorDialogState extends State<_FinanceSectionEditorDialog> {
  late final TextEditingController _controller;
  late String _iconKey;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.current?.name ?? '');
    _iconKey = widget.current?.iconKey ?? 'category';
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _confirm() {
    final name = _controller.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('نام بخش را وارد کنید.')),
      );
      return;
    }
    final duplicate = widget.existingSections.any((section) =>
        section.id != widget.current?.id && section.name.trim().toLowerCase() == name.toLowerCase());
    if (duplicate) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('این نام قبلاً استفاده شده است.')),
      );
      return;
    }
    Navigator.pop(
      context,
      FinanceSection(
        id: widget.current?.id ?? 'custom_${DateTime.now().microsecondsSinceEpoch}',
        name: name,
        iconKey: _iconKey,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: _sectionPanel,
      title: Text(widget.current == null ? 'افزودن بخش مالی' : 'ویرایش بخش مالی'),
      content: SizedBox(
        width: 340,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const ValueKey('finance-section-name'),
                controller: _controller,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'نام بخش'),
              ),
              const SizedBox(height: 16),
              const Text('انتخاب نماد', style: TextStyle(fontSize: 12, color: _sectionGold)),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: financeSectionIconCatalog.entries.map((entry) {
                  final selected = _iconKey == entry.key;
                  return InkWell(
                    key: ValueKey('finance-section-icon-${entry.key}'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => _iconKey = entry.key),
                    child: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: selected ? _sectionGold.withOpacity(.16) : Colors.white.withOpacity(.035),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: selected ? _sectionGold : Colors.white12),
                      ),
                      child: Icon(entry.value, color: selected ? _sectionGold : Colors.white70, size: 21),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('انصراف')),
        FilledButton(
          key: const ValueKey('confirm-finance-section'),
          onPressed: _confirm,
          child: const Text('تأیید'),
        ),
      ],
    );
  }
}
