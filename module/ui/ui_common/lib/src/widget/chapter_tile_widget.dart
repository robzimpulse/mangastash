import 'package:cached_network_image/cached_network_image.dart';
import 'package:core_environment/core_environment.dart';
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:entity_manga/entity_manga.dart';
import 'package:flutter/material.dart';
import 'package:intersperse/intersperse.dart';

import 'base/icon_with_text_widget.dart';
import 'base/image_info_widget.dart';
import 'date_display_scope.dart';

/// A chapter in a list. With [onTapCover], the cover has its own tap, for
/// example to open the title, and a placeholder stands in for a missing cover.
class ChapterTileWidget extends StatelessWidget {
  const ChapterTileWidget({
    super.key,
    this.onTap,
    this.padding = EdgeInsets.zero,
    this.title,
    this.language,
    this.uploadedAt,
    this.groups,
    this.isPrefetching = false,
    this.isDownloaded = false,
    this.lastReadAt,
    this.opacity = 1,
    this.onTapLongPress,
    this.cacheManager,
    this.mangaTitle,
    this.sourceIconUrl,
    this.coverUrl,
    this.onTapCover,
  });

  factory ChapterTileWidget.chapter({
    Manga? manga,
    required Chapter chapter,
    Key? key,
    VoidCallback? onTap,
    VoidCallback? onTapLongPress,
    VoidCallback? onTapCover,
    EdgeInsetsGeometry padding = EdgeInsets.zero,
    double opacity = 1,
    bool isPrefetching = false,
    bool isDownloaded = false,
    DateTime? lastReadAt,
    BaseCacheManager? cacheManager,
  }) {
    return ChapterTileWidget(
      key: key,
      mangaTitle: manga?.title,
      coverUrl: manga?.coverUrl,
      sourceIconUrl: manga?.source?.let(Sources.fromName)?.iconUrl,
      // Without a number, the label is already the title.
      title: [
        chapter.label,
        if (chapter.hasNumber) chapter.title,
      ].nonNulls.join(' - '),
      language: Language.fromCode(chapter.translatedLanguage),
      uploadedAt: chapter.readableAt,
      groups: chapter.scanlationGroup,
      onTap: onTap,
      onTapLongPress: onTapLongPress,
      onTapCover: onTapCover,
      padding: padding,
      opacity: opacity,
      isPrefetching: isPrefetching,
      isDownloaded: isDownloaded,
      lastReadAt: lastReadAt,
      cacheManager: cacheManager,
    );
  }

  final VoidCallback? onTap;
  final VoidCallback? onTapLongPress;
  final VoidCallback? onTapCover;
  final EdgeInsetsGeometry padding;
  final String? title;
  final String? groups;
  final Language? language;
  final DateTime? uploadedAt;
  final DateTime? lastReadAt;
  final bool isPrefetching;
  final bool isDownloaded;
  final double opacity;
  final String? sourceIconUrl;
  final String? mangaTitle;
  final String? coverUrl;
  final BaseCacheManager? cacheManager;

  Widget _cover() {
    final coverUrl = this.coverUrl;
    final image =
        coverUrl == null
            ? const SizedBox(
              width: 84,
              height: 84,
              child: Icon(Icons.broken_image_outlined),
            )
            : CachedNetworkImage(
              fit: BoxFit.cover,
              cacheManager: cacheManager,
              imageUrl: coverUrl,
              width: 84,
              errorWidget: (context, url, error) {
                return const Center(child: Icon(Icons.error));
              },
              progressIndicatorBuilder: (context, url, progress) {
                return Center(
                  child: CircularProgressIndicator(value: progress.progress),
                );
              },
            );
    if (onTapCover == null) return image;
    return Semantics(
      button: true,
      label: 'Open ${mangaTitle ?? 'title'}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTapCover,
        child: image,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mangaTitle = this.mangaTitle;
    final sourceIconUrl = this.sourceIconUrl;
    final uploadedAt = this.uploadedAt;
    final lastReadAt = this.lastReadAt;
    final dateDisplay = DateDisplayScope.of(context);

    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: InkWell(
        onTap: onTap,
        onLongPress: onTapLongPress,
        child: Opacity(
          opacity: opacity,
          child: Padding(
            padding: padding,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (coverUrl != null || onTapCover != null) ...[
                  _cover(),
                  SizedBox(width: 8),
                ],
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.start,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children:
                        <Widget>[
                          if (mangaTitle != null)
                            Text(
                              mangaTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          IconWithTextWidget(
                            icon: language?.flag(width: 20, height: 10),
                            text: Expanded(
                              child: Text(
                                title ?? ' - ',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          IconWithTextWidget(
                            icon: const Icon(Icons.people, size: 20),
                            text: Flexible(
                              child: Text(
                                groups ?? ' - ',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          IconWithTextWidget(
                            icon: const Icon(Icons.access_time, size: 20),
                            // A date is never cut, it takes another line.
                            text: Flexible(
                              child: Text(
                                uploadedAt == null
                                    ? ' - '
                                    : dateDisplay.text(uploadedAt),
                              ),
                            ),
                          ),
                          if (lastReadAt != null)
                            IconWithTextWidget(
                              icon: const Icon(
                                Icons.menu_book_outlined,
                                size: 20,
                              ),
                              text: Flexible(
                                child: Text(dateDisplay.text(lastReadAt)),
                              ),
                            ),
                        ].intersperse(const SizedBox(height: 4)).toList(),
                  ),
                ),
                if (isDownloaded)
                  const Padding(
                    padding: EdgeInsets.all(12.0),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: Icon(Icons.save),
                    ),
                  ),
                if (isPrefetching)
                  const Padding(
                    padding: EdgeInsets.all(12.0),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(),
                    ),
                  ),
                if (sourceIconUrl != null)
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: CachedNetworkImage(
                        cacheManager: cacheManager,
                        imageUrl: sourceIconUrl,
                        fit: BoxFit.contain,
                        errorWidget: (context, url, error) {
                          return ImageInfoWidget.error(
                            url: url,
                            error: error,
                          );
                        },
                        progressIndicatorBuilder: (context, url, progress) {
                          return ImageInfoWidget.loading(
                            url: url,
                            progress: progress.progress,
                          );
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
