part of 'editor.dart';

class _PhotoPicker extends StatelessWidget {
  const new({
    required this.make,
    required this.item,
    required this.photos,
    required this.projects,
    required this.onPhoto,
    required this.onCover,
  });
  final String make;
  final Json item;
  final List<Json> photos;
  final _Projects projects;
  final ValueChanged<Json> onPhoto;
  final ValueChanged<Json> onCover;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final current = projects.media(item);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GridView.builder(
        shrinkWrap: true,
        primary: false,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 120,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
        ),
        itemCount: photos.length,
        itemBuilder: (context, index) {
          final choice = photos[index];
          final active = identical(current, choice);
          final photo = CollectionMedia(choice).photo.json;
          return Semantics(
            button: true,
            selected: active,
            label: AppLocalizations.of(context)
                .collectionPhotoIndex(index + 1, photos.length),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => onPhoto(photo),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CollectionImage(choice, cover: const {}),
                  if (active) ...[
                    DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: colors.primary, width: 3),
                      ),
                    ),
                    PositionedDirectional(
                      top: 6,
                      end: 6,
                      child: CircleAvatar(
                        radius: 12,
                        backgroundColor: colors.primary,
                        child: Icon(
                          CraftskyIconsBold.check,
                          color: colors.onPrimary,
                          size: 16,
                        ),
                      ),
                    ),
                  ],
                  if (_manualCovers)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: TextButton(
                        onPressed: () => onCover(
                          {
                            'make': make,
                            'photo': photo,
                            'x': 5000,
                            'y': 5000,
                          },
                        ),
                        child: Text(
                          AppLocalizations.of(context).collectionUseForCover,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
