import '../../features/admin/payouts/payouts_repository.dart';
import '../../features/auth/data/account_repository.dart';
import '../../features/admin/settings/admin_settings_repository.dart';
import '../../features/career/data/career_repository.dart';
import '../../features/catalog/data/catalog_repository.dart';
import '../../features/certificates/data/certificates_repository.dart';
import '../../features/checkout/data/orders_repository.dart';
import '../../features/community/data/community_repository.dart';
import '../../features/corporate/data/assignments_repository.dart';
import '../../features/employer/data/talent_repository.dart';
import '../../features/explore/data/explore_repository.dart';
import '../../features/jobs/data/jobs_repository.dart';
import '../../features/learn/data/learn_repository.dart';
import '../../features/live/data/live_repository.dart';
import '../../features/notifications/data/notifications_repository.dart';
import '../../features/portfolio/data/portfolio_repository.dart';
import '../../features/quiz/data/quiz_repository.dart';
import '../../features/reviews/data/reviews_repository.dart';
import '../../features/tutor/data/tutor_repository.dart';
import '../../features/wallet/data/wallet_repository.dart';
import '../navigation/open_payment_page.dart';
import '../network/rest_client.dart';
import '../network/api_config.dart';
import '../network/token_store.dart';

/// Minimal service locator (the app does not use Riverpod providers yet).
/// Tests replace repositories with fakes and call [reset] afterwards.
class AppDependencies {
  static RestClient? _client;
  static AccountRepository? _auth;
  static TutorRepository? _tutor;
  static CatalogRepository? _catalog;
  static OrdersRepository? _orders;
  static NotificationsRepository? _notifications;
  static WalletRepository? _wallet;
  static ReviewsRepository? _reviews;
  static LearnRepository? _learn;
  static ExploreRepository? _explore;
  static QuizRepository? _quiz;
  static CertificatesRepository? _certificates;
  static CommunityRepository? _community;
  static LiveRepository? _live;
  static PortfolioRepository? _portfolio;
  static JobsRepository? _jobs;
  static CareerRepository? _career;
  static AdminSettingsRepository? _adminSettings;
  static TalentRepository? _talent;
  static PayoutsRepository? _payouts;
  static AssignmentsRepository? _assignments;
  static PaymentPageOpener? _paymentPage;

  /// One client (and token store) shared by every API repository.
  static RestClient get apiClient =>
      _client ??= RestClient(tokenStore: SecureTokenStore());

  static AccountRepository get authRepository => _auth ??= ApiConfig.useMockAuth
      ? MockAccountRepository()
      : ApiAccountRepository(apiClient);

  static set authRepository(AccountRepository value) => _auth = value;

  static TutorRepository get tutorRepository => _tutor ??= ApiConfig.useMockAuth
      ? MockTutorRepository()
      : ApiTutorRepository(apiClient);

  static set tutorRepository(TutorRepository value) => _tutor = value;

  static CatalogRepository get catalogRepository =>
      _catalog ??= ApiConfig.useMockAuth
          ? const OfflineCatalogRepository()
          : ApiCatalogRepository(apiClient);

  static set catalogRepository(CatalogRepository value) => _catalog = value;

  /// Opens the hosted payment page (Stripe Checkout, test mode).
  static PaymentPageOpener get paymentPageOpener =>
      _paymentPage ?? openPaymentPage;

  static set paymentPageOpener(PaymentPageOpener value) => _paymentPage = value;

  static OrdersRepository get ordersRepository =>
      _orders ??= ApiConfig.useMockAuth
          ? const OfflineOrdersRepository()
          : ApiOrdersRepository(apiClient);

  static set ordersRepository(OrdersRepository value) => _orders = value;

  static NotificationsRepository get notificationsRepository =>
      _notifications ??= ApiConfig.useMockAuth
          ? const OfflineNotificationsRepository()
          : ApiNotificationsRepository(apiClient);

  static set notificationsRepository(NotificationsRepository value) =>
      _notifications = value;

  static WalletRepository get walletRepository =>
      _wallet ??= ApiConfig.useMockAuth
          ? const OfflineWalletRepository()
          : ApiWalletRepository(apiClient);

  static set walletRepository(WalletRepository value) => _wallet = value;

  static ReviewsRepository get reviewsRepository =>
      _reviews ??= ApiConfig.useMockAuth
          ? const OfflineReviewsRepository()
          : ApiReviewsRepository(apiClient);

  static set reviewsRepository(ReviewsRepository value) => _reviews = value;

  static LearnRepository get learnRepository => _learn ??= ApiConfig.useMockAuth
      ? const OfflineLearnRepository()
      : ApiLearnRepository(apiClient);

  static set learnRepository(LearnRepository value) => _learn = value;

  static ExploreRepository get exploreRepository =>
      _explore ??= ApiConfig.useMockAuth
          ? const OfflineExploreRepository()
          : ApiExploreRepository(apiClient);

  static set exploreRepository(ExploreRepository value) => _explore = value;

  /// Only used for lessons that live on the server; the bundled demo quiz
  /// never calls it, so there is no offline variant.
  static QuizRepository get quizRepository =>
      _quiz ??= ApiQuizRepository(apiClient);

  static set quizRepository(QuizRepository value) => _quiz = value;

  static CertificatesRepository get certificatesRepository =>
      _certificates ??= ApiConfig.useMockAuth
          ? const OfflineCertificatesRepository()
          : ApiCertificatesRepository(apiClient);

  static set certificatesRepository(CertificatesRepository value) =>
      _certificates = value;

  static CommunityRepository get communityRepository =>
      _community ??= ApiConfig.useMockAuth
          ? const OfflineCommunityRepository()
          : ApiCommunityRepository(apiClient);

  static set communityRepository(CommunityRepository value) =>
      _community = value;

  static LiveRepository get liveRepository => _live ??= ApiConfig.useMockAuth
      ? const OfflineLiveRepository()
      : ApiLiveRepository(apiClient);

  static set liveRepository(LiveRepository value) => _live = value;

  static PortfolioRepository get portfolioRepository =>
      _portfolio ??= ApiConfig.useMockAuth
          ? const OfflinePortfolioRepository()
          : ApiPortfolioRepository(apiClient);

  static set portfolioRepository(PortfolioRepository value) =>
      _portfolio = value;

  static JobsRepository get jobsRepository => _jobs ??= ApiConfig.useMockAuth
      ? const OfflineJobsRepository()
      : ApiJobsRepository(apiClient);

  static set jobsRepository(JobsRepository value) => _jobs = value;

  static CareerRepository get careerRepository =>
      _career ??= ApiConfig.useMockAuth
          ? const OfflineCareerRepository()
          : ApiCareerRepository(apiClient);

  static set careerRepository(CareerRepository value) => _career = value;

  static AdminSettingsRepository get adminSettingsRepository =>
      _adminSettings ??= ApiConfig.useMockAuth
          ? const OfflineAdminSettingsRepository()
          : ApiAdminSettingsRepository(apiClient);

  static set adminSettingsRepository(AdminSettingsRepository value) =>
      _adminSettings = value;

  static TalentRepository get talentRepository =>
      _talent ??= ApiConfig.useMockAuth
          ? const OfflineTalentRepository()
          : ApiTalentRepository(apiClient);

  static set talentRepository(TalentRepository value) => _talent = value;

  static PayoutsRepository get payoutsRepository =>
      _payouts ??= ApiConfig.useMockAuth
          ? const OfflinePayoutsRepository()
          : ApiPayoutsRepository(apiClient);

  static set payoutsRepository(PayoutsRepository value) => _payouts = value;

  static AssignmentsRepository get assignmentsRepository =>
      _assignments ??= ApiConfig.useMockAuth
          ? const OfflineAssignmentsRepository()
          : ApiAssignmentsRepository(apiClient);

  static set assignmentsRepository(AssignmentsRepository value) =>
      _assignments = value;

  static void reset() {
    _client = null;
    _auth = null;
    _tutor = null;
    _catalog = null;
    _orders = null;
    _notifications = null;
    _wallet = null;
    _reviews = null;
    _learn = null;
    _explore = null;
    _quiz = null;
    _certificates = null;
    _community = null;
    _live = null;
    _portfolio = null;
    _jobs = null;
    _career = null;
    _adminSettings = null;
    _talent = null;
    _payouts = null;
    _assignments = null;
    _paymentPage = null;
  }
}
