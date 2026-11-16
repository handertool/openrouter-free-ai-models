import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../data/models/ai_profile.dart';

class MemoryEditorDialog extends StatefulWidget {
  const MemoryEditorDialog({
    super.key,
    required this.existing,
    required this.title,
    required this.textFieldKey,
    required this.saveButtonKey,
  });

  final UserMemory? existing;
  final String title;
  final Key textFieldKey;
  final Key saveButtonKey;

  @override
  State<MemoryEditorDialog> createState() => _MemoryEditorDialogState();
}

class _MemoryEditorDialogState extends State<MemoryEditorDialog> {
  late final TextEditingController _controller;
  MemoryCategory? _category;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.existing?.text);
    _category = widget.existing?.category;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: widget.textFieldKey,
              controller: _controller,
              minLines: 2,
              maxLines: 5,
              maxLength: 1000,
              decoration: const InputDecoration(labelText: 'Memory'),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'Category'),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<MemoryCategory>(
                    value: _category,
                    isExpanded: true,
                    onChanged: (value) => setState(() => _category = value),
                    items: [
                      const DropdownMenuItem<MemoryCategory>(
                        value: null,
                        child: Text('Not set'),
                      ),
                      for (final item in MemoryCategory.values)
                        DropdownMenuItem(value: item, child: Text(item.label)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        key: widget.saveButtonKey,
        onPressed: () {
          if (_controller.text.trim().isEmpty) {
            Navigator.pop(context);
            return;
          }
          final now = DateTime.now();
          final existing = widget.existing;
          Navigator.pop(
            context,
            existing == null
                ? UserMemory(
                    id: const Uuid().v4(),
                    text: _controller.text,
                    createdAt: now,
                    updatedAt: now,
                    category: _category,
                  )
                : existing.copyWith(
                    text: _controller.text,
                    category: _category,
                    updatedAt: now,
                  ),
          );
        },
        child: const Text('Save'),
      ),
    ],
  );
}
