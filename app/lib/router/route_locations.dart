/// Canonical route path strings. Both the router definitions and the redirect
/// logic reference these so the two can't drift.
class RouteLocations {
  new _();

  static const safety = '/safety';
  static const welcome = '/welcome';
  static const signIn = '/sign-in';
  static const addAccount = '/add-account';
  static const authComplete = '/auth/complete';
  static const accountDeletionReauthComplete =
      '/account-deletion/reauth-complete';
  static const onboarding = '/onboarding';
  static const accountEligibility = '/account-eligibility';
  static const feed = '/feed';
  static const manageFeedsChild = 'manage';
  // Alias: the post-auth home landing. Keep as a const reference to `feed`
  // so renaming the branch in one place updates both usages.
  static const String home = feed;
  static const projects = '/projects';
  static const search = '/search';
  static const searchTagsChild = 'tags';
  static const notifications = '/notifications';
  static const messages = '/messages';
  static const messageRequestsChild = 'requests';
  static const messageRequests = '$messages/$messageRequestsChild';
  static const newMessageChild = 'new';
  static const newMessage = '$messages/$newMessageChild';
  static const messageConversationChild = 'conversations/:conversationId';
  static const messageConversation = '$messages/$messageConversationChild';
  static const messagingSettings = '/settings/messaging';
  static const notificationSettingsChild = 'settings';
  static const collection = '/profiles/:did/collections/:rkey';
  static const postThread = '/posts/:did/:rkey';
  static const postLikesChild = 'likes';
  static const postRepostsChild = 'reposts';
  static const postQuotesChild = 'quotes';
  static const businessEvent = '/events/:did/:rkey';
  static const profile = '/profile';
  static const profiles = '/profiles';
  static const settings = '/settings';
  static const growthChild = 'growth';
  static const appearanceChild = 'appearance';
  static const privacyChild = 'privacy';
  static const languagesChild = 'languages';
  static const customisationChild = 'customisation';
  static const accountChild = 'account';
  static const subscriptionsChild = 'subscriptions';
  static const subscriptions = '$settings/$subscriptionsChild';
  static const moderationChild = 'moderation';
  static const aboutChild = 'about';
  static const businessChild = 'business';
  static const productsChild = 'products';
  static const eventsChild = 'events';
  static const instagramMigrationChild = 'instagram';
  static const instagramPostImportChild = 'posts';
  static const instagramFollowingImportChild = 'following';
  static const instagramSuggestionsChild = 'suggestions';
  static const instagramAccountChild = 'account';
  static const scheduledPosts = '/scheduled';
  static const drafts = '/drafts';
  static const savedPosts = '/saved';
  static const savedPostFolderChild = 'folder';
  static const mutualFollowersChild = 'mutual-followers';
  static const followersChild = 'followers';
  static const followingChild = 'following';
  static const mutedAccountsChild = 'muted';
  static const blockedAccountsChild = 'blocked';
  static const playgroundChild = 'playground';
}
