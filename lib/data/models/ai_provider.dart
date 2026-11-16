enum AiProvider {
  openRouter('OpenRouter', 'OpenRouter free models'),
  gemini('Gemini', 'Gemini free models'),
  groq('Groq', 'Groq free models'),
  nvidia('NVIDIA', 'NVIDIA models');

  const AiProvider(this.label, this.modelsLabel);

  final String label;
  final String modelsLabel;
}
