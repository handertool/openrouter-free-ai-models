import 'package:equatable/equatable.dart';

class AiModel extends Equatable {
  const AiModel({
    required this.id,
    required this.name,
    this.contextLength,
    this.maxCompletionTokens,
    this.inputModalities = const ['text'],
    this.description,
    this.supportedParameters,
  });

  /// OpenRouter's router that picks any available free model per request.
  static const autoRouterId = 'openrouter/free';

  static final _nonChatPattern = RegExp(r'safety|guard', caseSensitive: false);

  final String id;
  final String name;
  final int? contextLength;
  final int? maxCompletionTokens;
  final List<String> inputModalities;
  final String? description;

  /// API parameters the model accepts; null when unknown.
  final List<String>? supportedParameters;

  bool get isAutoRouter => id == autoRouterId;

  /// Whether the model can call tools (needed for live data). Unknown
  /// metadata is treated as capable; the request falls back if not.
  bool get supportsTools =>
      supportedParameters == null || supportedParameters!.contains('tools');

  factory AiModel.fromJson(Map<String, dynamic> json) {
    final architecture = json['architecture'] as Map<String, dynamic>? ?? {};
    final name = (json['name'] as String?)?.trim() ?? '';
    return AiModel(
      id: json['id'] as String,
      name: name.isNotEmpty ? name : json['id'] as String,
      contextLength: (json['context_length'] as num?)?.toInt(),
      maxCompletionTokens: (json['max_completion_tokens'] as num?)?.toInt(),
      inputModalities:
          (architecture['input_modalities'] as List<dynamic>? ?? ['text'])
              .cast<String>(),
      description: json['description'] as String?,
      supportedParameters: (json['supported_parameters'] as List<dynamic>?)
          ?.cast<String>(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'context_length': contextLength,
    'max_completion_tokens': maxCompletionTokens,
    'architecture': {'input_modalities': inputModalities},
    'description': description,
    'supported_parameters': ?supportedParameters,
  };

  /// True for zero-priced models that take text in and return only text.
  /// Excludes zero-priced previews without a `:free` variant (e.g. audio
  /// generators) and moderation classifiers that are not useful for chat.
  static bool isFreeChatModel(Map<String, dynamic> json) {
    final id = json['id'] as String? ?? '';
    if (!id.endsWith(':free') && id != autoRouterId) return false;
    if (_nonChatPattern.hasMatch(id)) return false;

    final pricing = json['pricing'] as Map<String, dynamic>? ?? {};
    final prompt = double.tryParse('${pricing['prompt'] ?? '0'}') ?? 1;
    final completion = double.tryParse('${pricing['completion'] ?? '0'}') ?? 1;
    if (prompt != 0 || completion != 0) return false;

    final architecture = json['architecture'] as Map<String, dynamic>? ?? {};
    final input = (architecture['input_modalities'] as List<dynamic>?) ?? [];
    final output = (architecture['output_modalities'] as List<dynamic>?) ?? [];
    return input.contains('text') &&
        output.length == 1 &&
        output.first == 'text';
  }

  @override
  List<Object?> get props => [
    id,
    name,
    contextLength,
    maxCompletionTokens,
    inputModalities,
    supportedParameters,
  ];
}
