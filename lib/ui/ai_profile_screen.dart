import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/models/ai_profile.dart';
import '../data/models/ai_provider.dart';
import '../data/models/project.dart';
import '../logic/memory/memory_cubit.dart';
import 'widgets/assistant_identity.dart';
import 'memory_editor_dialog.dart';
import 'project_memory_section.dart';

class AiProfileScreen extends StatefulWidget {
  const AiProfileScreen({
    super.key,
    required this.provider,
    this.project,
    this.photoPicker,
  });

  final AiProvider provider;
  final Project? project;
  final Future<Uint8List?> Function()? photoPicker;

  @override
  State<AiProfileScreen> createState() => _AiProfileScreenState();
}

class _AiProfileScreenState extends State<AiProfileScreen> {
  final _name = TextEditingController();
  final _topic = TextEditingController();
  AiProfile? _draft;
  bool _busy = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _draft ??= context.read<MemoryCubit>().state.profile;
    if (_name.text.isEmpty) _name.text = _draft!.name ?? '';
  }

  @override
  void dispose() {
    _name.dispose();
    _topic.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    final cubit = context.read<MemoryCubit>();
    final profile = _draft!.copyWith(name: _name.text);
    final requestContext = profile.requestContext(DateTime.now());
    if (requestContext != null &&
        requestContext != cubit.state.profile.requestContext(DateTime.now())) {
      final allowed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Share with ${widget.provider.label}?'),
          content: const Text(
            'Enabled personalization and memories will be '
            'sent with chat requests. Your photo stays on this device.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Allow and save'),
            ),
          ],
        ),
      );
      if (allowed != true || !mounted) return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final saved = await cubit.saveProfile(profile);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (saved) _draft = cubit.state.profile;
      _error = saved ? null : cubit.state.error;
    });
  }

  Future<Uint8List?> _pickPhoto() async {
    final picker = widget.photoPicker;
    if (picker != null) return picker();
    final result = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['png', 'jpg', 'jpeg'],
    );
    if (result == null) return null;
    final size = await result.length();
    if (size != null && size > 2000000) {
      throw const FormatException('Choose a PNG or JPEG image under 2 MB.');
    }
    return result.readAsBytes();
  }

  Future<void> _uploadPhoto() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final bytes = await _pickPhoto();
      if (bytes == null) return;
      final png =
          bytes.length >= 8 &&
          bytes[0] == 137 &&
          bytes[1] == 80 &&
          bytes[2] == 78 &&
          bytes[3] == 71;
      final jpeg = bytes.length >= 4 && bytes[0] == 255 && bytes[1] == 216;
      if ((!png && !jpeg) || bytes.length > 2000000) {
        throw const FormatException('Choose a PNG or JPEG image under 2 MB.');
      }
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      try {
        final descriptor = await ui.ImageDescriptor.encoded(buffer);
        try {
          if (descriptor.width * descriptor.height > 16000000) {
            throw const FormatException('Choose a smaller PNG or JPEG image.');
          }
          final codec = await descriptor.instantiateCodec(
            targetWidth: descriptor.width > 512 ? 512 : descriptor.width,
          );
          try {
            final frame = await codec.getNextFrame();
            try {
              final data = await frame.image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              if (data == null || data.lengthInBytes > 2000000) {
                throw const FormatException(
                  'Choose a smaller PNG or JPEG image.',
                );
              }
              if (mounted) {
                setState(
                  () => _draft = _draft!.copyWith(
                    photoBase64: base64Encode(
                      data.buffer.asUint8List(
                        data.offsetInBytes,
                        data.lengthInBytes,
                      ),
                    ),
                  ),
                );
              }
            } finally {
              frame.image.dispose();
            }
          } finally {
            codec.dispose();
          }
        } finally {
          descriptor.dispose();
        }
      } finally {
        buffer.dispose();
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Choose a valid PNG or JPEG image under 2 MB.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _addTopic() {
    final topic = _topic.text.trim();
    if (topic.isEmpty) return;
    setState(
      () => _draft = _draft!.copyWith(interests: [..._draft!.interests, topic]),
    );
    _topic.clear();
  }

  Future<void> _editMemory([UserMemory? existing]) async {
    final memory = await showDialog<UserMemory>(
      context: context,
      builder: (_) => MemoryEditorDialog(
        existing: existing,
        title: existing == null ? 'Add memory' : 'Edit memory',
        textFieldKey: const Key('memoryTextField'),
        saveButtonKey: const Key('saveMemory'),
      ),
    );
    if (memory != null && mounted) {
      setState(
        () => _draft = _draft!.copyWith(
          memories: [
            for (final prior in _draft!.memories)
              if (prior.id != memory.id) prior,
            memory,
          ],
        ),
      );
    }
  }

  Widget _dropdown<T>(
    String label,
    Key? fieldKey,
    T? selected,
    List<T> values,
    String Function(T) labelFor,
    ValueChanged<T?> onChanged,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: InputDecorator(
        decoration: InputDecoration(labelText: label),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            key: fieldKey,
            value: selected,
            isExpanded: true,
            onChanged: _busy ? null : onChanged,
            items: [
              const DropdownMenuItem(value: null, child: Text('Not set')),
              for (final value in values)
                DropdownMenuItem(
                  value: value,
                  child: Text(
                    labelFor(value),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = _draft!;
    return Scaffold(
      appBar: AppBar(
        title: const Text('AI profile'),
        actions: [
          IconButton(
            key: const Key('saveProfile'),
            tooltip: 'Save profile',
            onPressed: _busy ? null : _save,
            icon: const Icon(Icons.save_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AssistantIdentity(
                      profile: profile,
                      modelId: widget.provider.label,
                      size: 56,
                      avatarAction: IconButton.filledTonal(
                        tooltip: 'Upload AI photo',
                        onPressed: _busy ? null : _uploadPhoto,
                        style: IconButton.styleFrom(
                          minimumSize: const Size(40, 40),
                          maximumSize: const Size(40, 40),
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          shape: const CircleBorder(),
                        ),
                        icon: const Icon(Icons.camera_alt_outlined, size: 18),
                      ),
                    ),
                    Wrap(
                      children: [
                        if (profile.photoBase64 != null)
                          IconButton(
                            tooltip: 'Remove AI photo',
                            onPressed: _busy
                                ? null
                                : () => setState(
                                    () => _draft = profile.copyWith(
                                      photoBase64: null,
                                    ),
                                  ),
                            icon: const Icon(Icons.delete_outline),
                          ),
                      ],
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Text(
                          _error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    TextField(
                      key: const Key('aiNameField'),
                      controller: _name,
                      enabled: !_busy,
                      maxLength: 60,
                      decoration: const InputDecoration(labelText: 'AI name'),
                    ),
                    const SizedBox(height: 16),
                    _dropdown<AiTone>(
                      'Tone',
                      const Key('toneField'),
                      profile.tone,
                      AiTone.values,
                      (value) => value.label,
                      (value) => setState(
                        () => _draft = profile.copyWith(tone: value),
                      ),
                    ),
                    _dropdown<ExplanationStyle>(
                      'Explanation approach',
                      null,
                      profile.explanation,
                      ExplanationStyle.values,
                      (value) => value.label,
                      (value) => setState(
                        () => _draft = profile.copyWith(explanation: value),
                      ),
                    ),
                    _dropdown<TechnicalDepth>(
                      'Technical depth',
                      null,
                      profile.depth,
                      TechnicalDepth.values,
                      (value) => value.label,
                      (value) => setState(
                        () => _draft = profile.copyWith(depth: value),
                      ),
                    ),
                    _dropdown<AnswerLength>(
                      'Answer length',
                      null,
                      profile.length,
                      AnswerLength.values,
                      (value) => value.label,
                      (value) => setState(
                        () => _draft = profile.copyWith(length: value),
                      ),
                    ),
                    _dropdown<FeedbackStyle>(
                      'Feedback style',
                      null,
                      profile.feedback,
                      FeedbackStyle.values,
                      (value) => value.label,
                      (value) => setState(
                        () => _draft = profile.copyWith(feedback: value),
                      ),
                    ),
                    _dropdown<String>(
                      'Language',
                      null,
                      profile.language,
                      {
                        if (profile.language != null) profile.language!,
                        'English',
                        'Tamil',
                        'Hindi',
                        'Spanish',
                        'French',
                        'German',
                        'Japanese',
                      }.toList(),
                      (value) => value,
                      (value) => setState(
                        () => _draft = profile.copyWith(language: value),
                      ),
                    ),
                    Text(
                      'Interests',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final topic in {
                          'Physics',
                          'Biology',
                          'AI',
                          'Computer Science',
                          'Mathematics',
                          ...profile.interests,
                        })
                          FilterChip(
                            label: Text(topic),
                            selected: profile.interests.contains(topic),
                            onSelected: _busy
                                ? null
                                : (selected) => setState(
                                    () => _draft = profile.copyWith(
                                      interests: selected
                                          ? [...profile.interests, topic]
                                          : profile.interests
                                                .where(
                                                  (value) => value != topic,
                                                )
                                                .toList(),
                                    ),
                                  ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      key: const Key('customTopicField'),
                      controller: _topic,
                      enabled: !_busy,
                      maxLength: 60,
                      onSubmitted: (_) => _addTopic(),
                      decoration: InputDecoration(
                        labelText: 'Custom topic',
                        suffixIcon: IconButton(
                          tooltip: 'Add topic',
                          onPressed: _busy ? null : _addTopic,
                          icon: const Icon(Icons.add),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Memories',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    for (final memory in profile.memories)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(memory.text),
                            Wrap(
                              children: [
                                Switch(
                                  value: memory.enabled,
                                  onChanged: _busy
                                      ? null
                                      : (enabled) => setState(
                                          () => _draft = profile.copyWith(
                                            memories: [
                                              for (final prior
                                                  in profile.memories)
                                                prior.id == memory.id
                                                    ? prior.copyWith(
                                                        enabled: enabled,
                                                      )
                                                    : prior,
                                            ],
                                          ),
                                        ),
                                ),
                                IconButton(
                                  tooltip: 'Edit memory',
                                  onPressed: _busy
                                      ? null
                                      : () => _editMemory(memory),
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                                IconButton(
                                  tooltip: 'Delete memory',
                                  onPressed: _busy
                                      ? null
                                      : () => setState(
                                          () => _draft = profile.copyWith(
                                            memories: profile.memories
                                                .where(
                                                  (prior) =>
                                                      prior.id != memory.id,
                                                )
                                                .toList(),
                                          ),
                                        ),
                                  icon: const Icon(Icons.delete_outline),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    OutlinedButton.icon(
                      key: const Key('addMemory'),
                      onPressed: _busy ? null : () => _editMemory(),
                      icon: const Icon(Icons.add),
                      label: const Text('Add memory'),
                    ),
                    if (widget.project case final project?)
                      ProjectMemorySection(
                        project: project,
                        provider: widget.provider,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
