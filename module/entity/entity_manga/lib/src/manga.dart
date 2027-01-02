import 'dart:convert';
import 'dart:developer' as developer;

import 'package:collection/collection.dart';
import 'package:core_environment/core_environment.dart';
import 'package:equatable/equatable.dart';
import 'package:json_annotation/json_annotation.dart';
import 'package:manga_dex_api/manga_dex_api.dart';
import 'package:manga_service_drift/manga_service_drift.dart';

import '../entity_manga.dart';

part 'manga.g.dart';

@JsonSerializable(fieldRename: FieldRename.snake, explicitToJson: true)
class Manga extends Equatable {
  final String? id;

  final String? title;

  final String? coverUrl;

  final String? author;

  /// Co-artist credits (MangaDex `artist` relationships), separate from
  /// [author] (issue #131).
  final String? artist;

  final String? status;

  final String? description;

  final List<Tag>? tags;

  final String? webUrl;

  final String? source;

  final DateTime? createdAt;

  final DateTime? updatedAt;

  const Manga({
    this.id,
    this.title,
    this.coverUrl,
    this.author,
    this.artist,
    this.status,
    this.description,
    this.tags,
    this.webUrl,
    this.source,
    this.createdAt,
    this.updatedAt,
  });

  @override
  List<Object?> get props {
    return [
      id,
      title,
      coverUrl,
      author,
      artist,
      status,
      description,
      tags,
      webUrl,
      source,
      createdAt,
      updatedAt,
    ];
  }

  static Manga? fromDatabase(MangaModel? model) {
    return model?.manga?.let(
      (manga) => Manga.fromDrift(manga, tags: model.tags),
    );
  }

  /// [url] when it can be a real cover, null for a `data:` placeholder.
  ///
  /// Lazy-loading sites put a 1x1 `data:` image in `src`; saved as a cover it
  /// hides the real one (issue #195). Use it wherever a cover comes from a
  /// source script or from a stored row.
  static String? coverOrNull(String? url) {
    return url != null && url.startsWith('data:') ? null : url;
  }

  factory Manga.fromDrift(MangaDrift manga, {List<TagDrift> tags = const []}) {
    return Manga(
      id: manga.id,
      title: manga.title,
      coverUrl: coverOrNull(manga.coverUrl),
      author: manga.author,
      artist: manga.artist,
      status: manga.status,
      description: manga.description,
      webUrl: manga.webUrl,
      source: manga.source,
      tags: tags.map((e) => Tag.fromDrift(e)).toList(),
      createdAt: manga.createdAt,
      updatedAt: manga.updatedAt,
    );
  }

  MangaTablesCompanion get toDrift {
    return MangaTablesCompanion(
      id: Value.absentIfNull(id),
      title: Value.absentIfNull(title),
      coverUrl: Value.absentIfNull(coverUrl),
      author: Value.absentIfNull(author),
      artist: Value.absentIfNull(artist),
      status: Value.absentIfNull(status),
      description: Value.absentIfNull(description),
      webUrl: Value.absentIfNull(webUrl),
      source: Value.absentIfNull(source),
      createdAt: Value.absentIfNull(createdAt),
      updatedAt: Value.absentIfNull(updatedAt),
    );
  }

  factory Manga.fromJson(Map<String, dynamic> json) {
    return _$MangaFromJson(json);
  }

  Map<String, dynamic> toJson() => _$MangaToJson(this);

  Manga copyWith({
    String? id,
    String? title,
    String? coverUrl,
    String? author,
    String? artist,
    String? status,
    String? description,
    List<Tag>? tags,
    String? webUrl,
    String? source,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Manga(
      id: id ?? this.id,
      title: title ?? this.title,
      coverUrl: coverUrl ?? this.coverUrl,
      author: author ?? this.author,
      artist: artist ?? this.artist,
      status: status ?? this.status,
      description: description ?? this.description,
      tags: tags ?? this.tags,
      webUrl: webUrl ?? this.webUrl,
      source: source ?? this.source,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory Manga.from({required MangaData data}) {
    final filename =
        data.relationships
            ?.whereType<Relationship<CoverArtDataAttributes>>()
            .firstOrNull
            ?.attributes
            ?.fileName;

    final titles = [data.attributes?.title, ...?data.attributes?.altTitles];
    final title = titles.nonNulls.filled;
    final description = data.attributes?.description;

    // Author and artist relationships share the same attribute shape and
    // both parse as Relationship<AuthorDataAttributes>; the `type` field
    // tells them apart (issue #131). join(' | ') yields '' when no name
    // matched — that maps to null, because Value.absentIfNull('') would
    // persist an empty string into the column and render a trailing
    // separator in the credits line (review on #188).
    final credits = data.relationships
        ?.whereType<Relationship<AuthorDataAttributes>>()
        .toList();
    String? names(String type) {
      final joined = credits
              ?.where((e) => e.type == type)
              .map((e) => e.attributes?.name)
              .nonNulls
              .join(' | ') ??
          '';
      return joined.isEmpty ? null : joined;
    }

    return Manga(
      id: data.id,
      title: title?.en ?? title?.jaRo ?? title?.zhRo ?? title?.first,
      description: description?.en ?? description?.first,
      coverUrl: filename?.let(
        (filename) => data.id?.let(
          (id) => 'https://uploads.mangadex.org/covers/$id/$filename',
        ),
      ),
      status: data.attributes?.status,
      tags: data.attributes?.tags?.map((e) => Tag.from(data: e)).toList(),
      author: names(Include.author.rawValue),
      artist: names(Include.artist.rawValue),
      webUrl: data.id?.let((id) => 'https://mangadex.org/title/$id'),
    );
  }

  Manga merge({Manga? other}) {
    return copyWith(
      id: id ?? other?.id,
      title: title ?? other?.title,
      coverUrl: coverUrl ?? other?.coverUrl,
      author: author ?? other?.author,
      artist: artist ?? other?.artist,
      status: status ?? other?.status,
      description: description ?? other?.description,
      tags: tags?.isNotEmpty == true ? tags : other?.tags,
      webUrl: webUrl ?? other?.webUrl,
      source: source ?? other?.source,
      createdAt: createdAt ?? other?.createdAt,
      updatedAt: updatedAt ?? other?.updatedAt,
    );
  }

  String toJsonString() => json.encode(toJson());

  static Manga? fromJsonString(String value) {
    try {
      return Manga.fromJson(json.decode(value) as Map<String, dynamic>);
    } catch (e, st) {
      // Corrupt cached JSON degrades to null by design; log it so the
      // failure is visible in DevTools instead of silent (issue #131).
      developer.log(
        'fromJsonString failed',
        name: 'Manga',
        error: e,
        stackTrace: st,
      );
      return null;
    }
  }

  bool get propertiesFilled {
    return [
      title != null,
      author != null,
      description != null,
      coverUrl != null,
      (tags ?? []).isNotEmpty,
    ].every((e) => e);
  }
}
