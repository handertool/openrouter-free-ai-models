import 'package:equatable/equatable.dart';

/// A web page an answer drew on (from OpenRouter `url_citation` annotations).
class WebSource extends Equatable {
  const WebSource({required this.url, this.title});

  final String url;
  final String? title;

  String get host => Uri.tryParse(url)?.host.replaceFirst('www.', '') ?? url;

  factory WebSource.fromJson(Map<String, dynamic> json) =>
      WebSource(url: json['url'] as String, title: json['title'] as String?);

  Map<String, dynamic> toJson() => {'url': url, 'title': ?title};

  @override
  List<Object?> get props => [url, title];
}
