import 'package:ab_learning_app/core/di/app_dependencies.dart';
import 'package:ab_learning_app/features/admin/payouts/payouts_repository.dart';
import 'package:ab_learning_app/features/auth/data/account_repository.dart';
import 'package:ab_learning_app/features/admin/settings/admin_settings_repository.dart';
import 'package:ab_learning_app/features/career/data/career_repository.dart';
import 'package:ab_learning_app/features/catalog/data/catalog_repository.dart';
import 'package:ab_learning_app/features/checkout/data/orders_repository.dart';
import 'package:ab_learning_app/features/certificates/data/certificates_repository.dart';
import 'package:ab_learning_app/features/community/data/community_repository.dart';
import 'package:ab_learning_app/features/corporate/data/assignments_repository.dart';
import 'package:ab_learning_app/features/employer/data/talent_repository.dart';
import 'package:ab_learning_app/features/explore/data/explore_repository.dart';
import 'package:ab_learning_app/features/jobs/data/jobs_repository.dart';
import 'package:ab_learning_app/features/learn/data/learn_repository.dart';
import 'package:ab_learning_app/features/live/data/live_repository.dart';
import 'package:ab_learning_app/features/portfolio/data/portfolio_repository.dart';
import 'package:ab_learning_app/features/notifications/data/notifications_repository.dart';
import 'package:ab_learning_app/features/reviews/data/reviews_repository.dart';
import 'package:ab_learning_app/features/wallet/data/wallet_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const mobileSize = Size(375, 812);
const desktopSize = Size(1440, 900);

void useViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// Replaces the real (network) auth repository with an instant in-memory one
/// for the current test file.
void installMockAuth() {
  setUp(() {
    AppDependencies.authRepository =
        MockAccountRepository(latency: Duration.zero);
    AppDependencies.catalogRepository = const OfflineCatalogRepository();
    AppDependencies.ordersRepository = const OfflineOrdersRepository();
    AppDependencies.notificationsRepository =
        const OfflineNotificationsRepository();
    AppDependencies.walletRepository = const OfflineWalletRepository();
    AppDependencies.reviewsRepository = const OfflineReviewsRepository();
    AppDependencies.learnRepository = const OfflineLearnRepository();
    AppDependencies.exploreRepository = const OfflineExploreRepository();
    AppDependencies.certificatesRepository =
        const OfflineCertificatesRepository();
    AppDependencies.communityRepository = const OfflineCommunityRepository();
    AppDependencies.liveRepository = const OfflineLiveRepository();
    AppDependencies.jobsRepository = const OfflineJobsRepository();
    AppDependencies.careerRepository = const OfflineCareerRepository();
    AppDependencies.adminSettingsRepository =
        const OfflineAdminSettingsRepository();
    AppDependencies.talentRepository = const OfflineTalentRepository();
    AppDependencies.payoutsRepository = const OfflinePayoutsRepository();
    AppDependencies.assignmentsRepository =
        const OfflineAssignmentsRepository();
    AppDependencies.portfolioRepository = const OfflinePortfolioRepository();
  });
  tearDown(AppDependencies.reset);
}
