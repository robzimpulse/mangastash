import 'package:flutter/material.dart';

/// Stands in for an image that loads or failed. The ring and the icon get
/// smaller in a small box; only a wide page shows the error as a text.
class ImageInfoWidget extends StatelessWidget {
  const ImageInfoWidget({super.key, required this.child});

  final WidgetBuilder child;

  factory ImageInfoWidget.error({
    required String url,
    required Object error,
    VoidCallback? onTapRefresh,
  }) {
    return ImageInfoWidget(
      child: (context) {
        return LayoutBuilder(
          builder: (context, constraint) {
            if (constraint.maxWidth > 200 && !constraint.hasBoundedHeight) {
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '$error ($url)',
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (onTapRefresh != null) ...[
                      const SizedBox(height: 16),
                      OutlinedButton(
                        onPressed: onTapRefresh,
                        child: Text('Retry'),
                      ),
                    ],
                  ],
                ),
              );
            }

            return const FittedBox(
              fit: BoxFit.scaleDown,
              child: Icon(Icons.error),
            );
          },
        );
      },
    );
  }

  factory ImageInfoWidget.loading({required String url, double? progress}) {
    return ImageInfoWidget(
      child: (context) {
        final ring = FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox.square(
            dimension: 32,
            child: CircularProgressIndicator(value: progress),
          ),
        );
        return LayoutBuilder(
          builder: (context, constraint) {
            if (constraint.hasBoundedHeight) return ring;
            // A page of the reader: with less height, more pages are in the
            // window and load at once.
            return Padding(padding: const EdgeInsets.all(16), child: ring);
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Center(child: Builder(builder: child));
  }
}
