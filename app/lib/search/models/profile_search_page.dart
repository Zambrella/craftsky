import 'package:craftsky_app/business/models/business_profile.dart';
import 'package:craftsky_app/profile/models/profile_account_summary.dart';
import 'package:craftsky_app/profile/models/profile_customisation.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:dart_mappable/dart_mappable.dart';

part 'profile_search_page.mapper.dart';

// AppView deliberately omits relationship details from blocked search shells.
class ProfileSearchWireHook extends MappingHook {
  const new();

  @override
  Object? beforeDecode(Object? value) {
    if (value is Map<String, dynamic> &&
        (value['blocking'] == true || value['blockedBy'] == true)) {
      return <String, dynamic>{...value, 'viewerIsFollowing': false};
    }
    return value;
  }
}

@MappableClass(
  hook: ProfileSearchWireHook(),
  includeCustomMappers: [
    DidMapper(),
    HandleMapper(),
    ProfileCustomisationMapper(),
  ],
)
class ProfileSearchResult with ProfileSearchResultMappable {
  new({
    required String did,
    required String handle,
    required this.isCraftskyProfile,
    required this.viewerIsFollowing,
    this.crafts = const [],
    this.accountType,
    this.displayName,
    this.description,
    this.avatar,
    this.customisation = ProfileCustomisation.defaults,
  }) : did = Did.parse(did),
       handle = Handle.parse(handle);

  final Did did;
  final Handle handle;
  final bool isCraftskyProfile;
  final bool viewerIsFollowing;
  final List<String> crafts;
  final AccountType? accountType;

  bool get isBusiness => accountType == AccountType.business;
  final String? displayName;
  final String? description;
  final String? avatar;
  final ProfileCustomisation customisation;

  ProfileAccountSummary get summary => ProfileAccountSummary(
    did: did,
    handle: handle,
    isCraftskyProfile: isCraftskyProfile,
    displayName: displayName,
    description: description,
    avatar: avatar,
    crafts: crafts,
    accountType: accountType,
    customisation: customisation,
  );
}

@MappableClass(ignoreNull: true)
class ProfileSearchPage with ProfileSearchPageMappable {
  const new({required this.items, this.cursor});

  final List<ProfileSearchResult> items;
  final String? cursor;
}
