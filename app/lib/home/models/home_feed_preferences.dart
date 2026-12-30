import 'package:craftsky_app/home/models/home_feed_definition.dart';

typedef HomeFeedLayout = ({
  List<HomeFeedDefinition> visible,
  List<HomeFeedDefinition> hidden,
});

class HomeFeedPreferences {
  const new({
    this.feedOrder = const [],
    this.hiddenFeedIds = const [],
    this.revision = 0,
  });

  factory fromJson(Map<String, dynamic> json) => HomeFeedPreferences(
    feedOrder: List<String>.from(json['feedOrder'] as List<Object?>),
    hiddenFeedIds: List<String>.from(
      json['hiddenFeedIds'] as List<Object?>,
    ),
    revision: json['revision'] as int,
  );

  final List<String> feedOrder;
  final List<String> hiddenFeedIds;
  final int revision;

  Map<String, Object> toJson() => {
    'feedOrder': feedOrder,
    'hiddenFeedIds': hiddenFeedIds,
    'revision': revision,
  };

  HomeFeedLayout arrange(List<HomeFeedDefinition> catalog) {
    final feedsById = {for (final feed in catalog) feed.id: feed};
    final order = feedOrder.toList();
    final anchor = order.indexOf(HomeFeedDefinition.extendedNetworkId);
    if (anchor >= 0 && !order.contains('challenges')) {
      order.insert(anchor + 1, 'challenges');
    }
    final feeds = [
      for (final id in order) ?feedsById.remove(id),
      ...feedsById.values,
    ];
    final hiddenIds = hiddenFeedIds.toSet();
    final visible = feeds
        .where((feed) => !hiddenIds.contains(feed.id))
        .toList();
    final hidden = feeds.where((feed) => hiddenIds.contains(feed.id)).toList();
    // The saved visible feed may be unavailable on this client version.
    if (visible.isEmpty && hidden.isNotEmpty) visible.add(hidden.removeAt(0));
    return (visible: visible, hidden: hidden);
  }

  HomeFeedPreferences withLayout(HomeFeedLayout layout) {
    final visible = layout.visible.map((feed) => feed.id);
    final hidden = layout.hidden.map((feed) => feed.id);
    final known = {...visible, ...hidden};
    final previousHidden = hiddenFeedIds.toSet();
    final unknown = feedOrder.where((id) => !known.contains(id));
    final nextHidden = [...hidden, ...unknown.where(previousHidden.contains)];
    return HomeFeedPreferences(
      feedOrder: [
        ...visible,
        ...unknown.where((id) => !previousHidden.contains(id)),
        ...nextHidden,
      ],
      hiddenFeedIds: nextHidden,
      revision: revision,
    );
  }
}
