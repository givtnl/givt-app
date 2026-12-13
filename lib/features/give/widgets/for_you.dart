import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:givt_app/app/injection/injection.dart';
import 'package:givt_app/app/routes/app_router.dart';
import 'package:givt_app/app/routes/routes.dart';
import 'package:givt_app/core/enums/enums.dart';
import 'package:givt_app/features/family/shared/widgets/texts/texts.dart';
import 'package:givt_app/features/give/bloc/bloc.dart';
import 'package:givt_app/features/give/cubit/featured_door_to_door_cubit.dart';
import 'package:givt_app/features/give/cubit/for_you_goals_cubit.dart';
import 'package:givt_app/features/give/models/models.dart';
import 'package:givt_app/features/give/utils/for_you_favorite_cards_sorting.dart';
import 'package:givt_app/features/give/widgets/door_to_door_suggestion_card.dart';
import 'package:givt_app/l10n/l10n.dart';
import 'package:givt_app/shared/design_system/design_system.dart';
import 'package:givt_app/shared/models/analytics_event.dart';
import 'package:givt_app/shared/models/collect_group.dart';
import 'package:givt_app/shared/models/organisation_goals.dart';
import 'package:givt_app/utils/utils.dart';
import 'package:go_router/go_router.dart';

const _otherWayLocationImage = 'assets/images/for_you/location_based.png';
const _otherWayQrImage = 'assets/images/for_you/givt_qr.png';
const _otherWayBeaconImage = 'assets/images/for_you/collection_device.png';

class ForYou extends StatefulWidget {
  const ForYou({
    super.key,
  });

  @override
  State<ForYou> createState() => _ForYouState();
}

class _ForYouState extends State<ForYou>
    with
        AutomaticKeepAliveClientMixin<ForYou>,
        WidgetsBindingObserver,
        RouteAware {
  late final ForYouGoalsCubit _goalsCubit;
  late final FeaturedDoorToDoorCubit _featuredDoorToDoorCubit;
  late final PageController _favoritesController;
  ModalRoute<void>? _subscribedRoute;
  bool _wasPaused = false;
  bool _hasRefreshedFavorites = false;
  int _favoritesIndex = 0;

  static const double _sidePadding = 8;

  @override
  void initState() {
    super.initState();
    _goalsCubit = ForYouGoalsCubit(getIt(), getIt());
    _featuredDoorToDoorCubit = FeaturedDoorToDoorCubit(getIt(), getIt());
    _favoritesController = PageController(viewportFraction: 0.92);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _hasRefreshedFavorites) {
        return;
      }
      final organisationState = context.read<OrganisationBloc>().state;
      if (_favoriteOrganisations(organisationState).isNotEmpty) {
        _refreshFavoriteGoals();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is ModalRoute<void> && route != _subscribedRoute) {
      if (_subscribedRoute != null) {
        AppRouter.routeObserver.unsubscribe(this);
      }
      _subscribedRoute = route;
      AppRouter.routeObserver.subscribe(this, route);
    }
  }

  @override
  void didPopNext() {
    _refreshFavoriteGoals();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _wasPaused = true;
      return;
    }
    if (state != AppLifecycleState.resumed || !_wasPaused || !mounted) {
      return;
    }
    _wasPaused = false;
    if (ModalRoute.of(context)?.isCurrent ?? false) {
      _refreshFavoriteGoals();
    }
  }

  List<CollectGroup> _favoriteOrganisations(OrganisationState state) {
    final favoriteIds = state.favoritedOrganisations.toSet();
    return state.filteredOrganisations
        .where((org) => favoriteIds.contains(org.nameSpace))
        .toList();
  }

  void _refreshFavoriteGoals() {
    if (!mounted) {
      return;
    }
    _hasRefreshedFavorites = true;
    final organisationState = context.read<OrganisationBloc>().state;
    final favoriteIds = _favoriteOrganisations(
      organisationState,
    ).map((org) => org.nameSpace).toList();
    _goalsCubit.loadForFavorites(favoriteIds);
  }

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    AppRouter.routeObserver.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    _goalsCubit.close();
    _featuredDoorToDoorCubit.close();
    _favoritesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final locals = context.l10n;
    return BlocListener<OrganisationBloc, OrganisationState>(
      listenWhen: (previous, current) =>
          previous.favoritedOrganisations != current.favoritedOrganisations ||
          previous.filteredOrganisations != current.filteredOrganisations,
      listener: (context, state) {
        if (ModalRoute.of(context)?.isCurrent ?? true) {
          _refreshFavoriteGoals();
        }
      },
      child: BlocBuilder<OrganisationBloc, OrganisationState>(
        builder: (context, state) {
          final favoriteOrganisations = _favoriteOrganisations(state);
          final sortedFavoriteOrganisations = sortForYouFavoriteCards(
            favoriteOrganisations,
          );
          return BlocBuilder<ForYouGoalsCubit, ForYouGoalsState>(
            bloc: _goalsCubit,
            builder: (context, goalsState) {
              return SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 24),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: _sidePadding,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 24),
                      if (sortedFavoriteOrganisations.isEmpty)
                        _buildEmptyState(context)
                      else ...[
                        _buildFavoritesCarousel(
                          context,
                          sortedFavoriteOrganisations,
                          goalsState,
                        ),
                        const SizedBox(height: 12),
                        _buildPageIndicators(
                          context,
                          count: sortedFavoriteOrganisations.length + 1,
                          current: _favoritesIndex,
                        ),
                      ],
                      BlocBuilder<
                        FeaturedDoorToDoorCubit,
                        FeaturedDoorToDoorState
                      >(
                        bloc: _featuredDoorToDoorCubit,
                        builder: (context, featuredState) {
                          return _buildDoorToDoorSuggestion(
                            context,
                            organisationState: state,
                            featuredState: featuredState,
                          );
                        },
                      ),
                      const SizedBox(height: 24),
                      TitleMediumText(
                        locals.forYouOtherWaysToGive,
                        color: FunTheme.of(context).secondary20,
                      ),
                      const SizedBox(height: 16),
                      _buildSearchRow(
                        context,
                        title: locals.forYouSearchOrganizations,
                        analyticsEvent: AnalyticsEvent(
                          AnalyticsEventName.forYouSearchTapped,
                        ),
                      ),
                      const SizedBox(height: 16),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          // Layout: 2 full tiles + a peek of the 3rd.
                          const gap = 12.0;
                          const thirdPeek = 32.0;
                          final tileWidth =
                              (constraints.maxWidth - gap - thirdPeek) / 2;

                          // IntrinsicHeight: grow with content, then
                          // stretch all 3 tiles to the tallest one.
                          return IntrinsicHeight(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              clipBehavior: Clip.none,
                              physics: const BouncingScrollPhysics(),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  SizedBox(
                                    width: tileWidth,
                                    child: _buildOtherWayTile(
                                      context,
                                      title: locals.forYouLocationBasedTitle,
                                      subtitle:
                                          locals.forYouLocationBasedSubtitle,
                                      imageUrl: _otherWayLocationImage,
                                      variant: FunTileVariant.two,
                                      analyticsEvent: AnalyticsEvent(
                                        AnalyticsEventName
                                            .forYouOtherWaysLocationTapped,
                                      ),
                                      onTap: () => _openForYouDiscovery(
                                        ForYouEntrySource.location,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: gap),
                                  SizedBox(
                                    width: tileWidth,
                                    child: _buildOtherWayTile(
                                      context,
                                      title: locals.forYouQrCodeTitle,
                                      subtitle: locals.forYouQrCodeSubtitle,
                                      imageUrl: _otherWayQrImage,
                                      variant: FunTileVariant.one,
                                      analyticsEvent: AnalyticsEvent(
                                        AnalyticsEventName
                                            .forYouOtherWaysQrTapped,
                                      ),
                                      onTap: () => _openForYouDiscovery(
                                        ForYouEntrySource.qrCode,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: gap),
                                  SizedBox(
                                    width: tileWidth,
                                    child: _buildOtherWayTile(
                                      context,
                                      title: locals.forYouCollectionDeviceTitle,
                                      subtitle:
                                          locals.forYouCollectionDeviceSubtitle,
                                      imageUrl: _otherWayBeaconImage,
                                      variant: FunTileVariant.three,
                                      analyticsEvent: AnalyticsEvent(
                                        AnalyticsEventName
                                            .forYouOtherWaysBeaconTapped,
                                      ),
                                      onTap: () => _openForYouDiscovery(
                                        ForYouEntrySource.collectionDevice,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final locals = context.l10n;

    return FunMissionCard(
      uiModel: FunMissionCardUIModel(
        headerIcon: FunIcon.heart(),
        title: locals.forYouEmptyFavoritesTitle,
        description: locals.forYouEmptyFavoritesBody,
      ),
      analyticsEvent: AnalyticsEvent(
        AnalyticsEventName.forYouSearchTapped,
      ),
      onTap: () => _openForYouList(ForYouEntrySource.emptyState),
    );
  }

  Widget _buildAddFavoriteCard(BuildContext context) {
    final theme = FunTheme.of(context);
    final locals = context.l10n;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () {
        AnalyticsHelper.logEvent(
          eventName: AnalyticsEventName.forYouSearchTapped,
        );
        _openForYouList(ForYouEntrySource.emptyState);
      },
      child: Container(
        decoration: BoxDecoration(
          color: theme.highlight99,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: theme.neutralVariant90,
            width: theme.borderWidthThinner,
          ),
        ),
        padding: const EdgeInsets.fromLTRB(12, 16, 12, 16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            FunIcon.heart(
              iconColor: theme.primary20,
              iconSize: 24,
              circleSize: 24,
            ),
            const SizedBox(height: 12),
            TitleSmallText(
              locals.forYouEmptyFavoritesTitle,
              color: theme.primary20,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            BodySmallText(
              locals.forYouEmptyFavoritesBody,
              color: theme.primary40,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  OrganisationGoalsSummary? _visibleSummaryFor(
    CollectGroup organisation,
    ForYouGoalsState goalsState,
  ) {
    if (goalsState.isOffline) {
      return null;
    }
    return goalsState.summariesByCollectGroupId[organisation.nameSpace];
  }

  Widget _buildFavoritesCarousel(
    BuildContext context,
    List<CollectGroup> favoriteOrganisations,
    ForYouGoalsState goalsState,
  ) {
    return Stack(
      children: [
        // Invisible cards to define stack height
        // using the tallest favorite card.
        ...favoriteOrganisations.map((organisation) {
          return IgnorePointer(
            child: Opacity(
              opacity: 0,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: _buildFavoriteCard(
                  context,
                  organisation: organisation,
                  summary: _visibleSummaryFor(organisation, goalsState),
                ),
              ),
            ),
          );
        }),
        IgnorePointer(
          child: Opacity(
            opacity: 0,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: _buildAddFavoriteCard(context),
            ),
          ),
        ),
        Positioned.fill(
          child: PageView.builder(
            clipBehavior: Clip.none,
            padEnds: false,
            controller: _favoritesController,
            onPageChanged: (index) => setState(() => _favoritesIndex = index),
            itemCount: favoriteOrganisations.length + 1,
            itemBuilder: (context, index) {
              if (index == favoriteOrganisations.length) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: _buildAddFavoriteCard(context),
                );
              }
              final organisation = favoriteOrganisations[index];
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: _buildFavoriteCard(
                  context,
                  organisation: organisation,
                  summary: _visibleSummaryFor(organisation, goalsState),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildFavoriteCard(
    BuildContext context, {
    required CollectGroup organisation,
    required OrganisationGoalsSummary? summary,
  }) {
    final theme = FunTheme.of(context);
    final allocationsCount = summary?.allocationsCount ?? 0;
    final qrCodesCount = summary?.qrCodesCount ?? 0;
    final hasAllocationGoals = allocationsCount > 0;
    final hasGeneralGoals = qrCodesCount > 0;
    final hasAnyGoalText = hasAllocationGoals || hasGeneralGoals;

    return IntrinsicHeight(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _openForYouGiving(organisation),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: theme.highlight99,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: theme.neutralVariant90,
                  width: theme.borderWidthThinner,
                ),
              ),
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CollectGroupType.getFunIconByType(
                        organisation.type,
                      ).copyWith(
                        padding: EdgeInsets.zero,
                        circleSize: 44,
                        iconSize: 20,
                        circleColorOverride: theme.primary95,
                        iconColorOverride: theme.primary20,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            LabelMediumText(
                              organisation.orgName,
                              color: theme.primary20,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (hasAnyGoalText) ...[
                    const SizedBox(height: 12),
                    Container(
                      height: 1,
                      color: theme.neutralVariant95,
                    ),
                    const SizedBox(height: 12),
                    if (hasAllocationGoals)
                      BodySmallText(
                        allocationsCount == 1
                            ? context.l10n.forYouGoalsCountCollectionsOne
                            : context.l10n.forYouGoalsCountCollectionsMany(
                                allocationsCount,
                              ),
                        color: theme.primary20,
                      ),
                    if (hasGeneralGoals)
                      BodySmallText(
                        qrCodesCount == 1
                            ? context.l10n.forYouGoalsCountGeneralOne
                            : context.l10n.forYouGoalsCountGeneralMany(
                                qrCodesCount,
                              ),
                        color: theme.primary20,
                      ),
                  ],
                ],
              ),
            ),
            Positioned(
              top: -16,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: theme.error90,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FunIcon.heart(
                        iconColor: theme.error40,
                        iconSize: 14,
                        circleSize: 14,
                      ),
                      const SizedBox(width: 6),
                      LabelSmallText(
                        context.l10n.forYouFavoriteTag,
                        color: theme.error40,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPageIndicators(
    BuildContext context, {
    required int count,
    required int current,
  }) {
    final theme = FunTheme.of(context);
    final dotCount = count.clamp(1, 5);
    final effectiveCurrent = current.clamp(0, dotCount - 1);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(dotCount, (index) {
        final isSelected = index == effectiveCurrent;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          margin: const EdgeInsets.symmetric(horizontal: 4),
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isSelected ? theme.primary20 : theme.neutral80,
          ),
        );
      }),
    );
  }

  Widget _buildSearchRow(
    BuildContext context, {
    required String title,
    required AnalyticsEvent analyticsEvent,
  }) {
    return FunInput(
      hintText: title,
      readOnly: true,
      heroTag: 'discover_search_input_hero',
      prefixIcon: Icon(
        Icons.search,
        color: FunTheme.of(context).neutral40,
      ),
      analyticsEvent: analyticsEvent,
      onTap: () => _openForYouList(ForYouEntrySource.search),
    );
  }

  Widget _buildOtherWayTile(
    BuildContext context, {
    required String title,
    required String subtitle,
    required String imageUrl,
    required FunTileVariant variant,
    required AnalyticsEvent analyticsEvent,
    required VoidCallback onTap,
  }) {
    return FunTile(
      iconPath: imageUrl,
      analyticsEvent: analyticsEvent,
      onTap: onTap,
      variant: variant,
      mainAxisAlignment: MainAxisAlignment.center,
      titleBig: title,
      subtitle: subtitle,
    );
  }

  void _openForYouList(ForYouEntrySource source) {
    context.goNamed(
      Pages.forYouList.name,
      extra: ForYouFlowContext(source: source).toMap(),
    );
  }

  void _openForYouDiscovery(ForYouEntrySource source) {
    final namedRoute = switch (source) {
      ForYouEntrySource.location => Pages.forYouByLocation.name,
      ForYouEntrySource.qrCode => Pages.forYouByQrCode.name,
      ForYouEntrySource.collectionDevice => Pages.forYouByBeacon.name,
      _ => Pages.forYouList.name,
    };

    context.goNamed(
      namedRoute,
      extra: ForYouFlowContext(source: source).toMap(),
    );
  }

  void _openForYouGiving(CollectGroup organisation) {
    AnalyticsHelper.logEvent(
      eventName: AnalyticsEventName.forYouFavoriteTapped,
      eventProperties: {
        'organisation_name': organisation.orgName,
      },
    );
    context.goNamed(
      Pages.forYouGiving.name,
      extra: ForYouFlowContext(
        source: ForYouEntrySource.favorite,
        selectedOrganisation: organisation,
      ).toMap(),
    );
  }

  Widget _buildDoorToDoorSuggestion(
    BuildContext context, {
    required OrganisationState organisationState,
    required FeaturedDoorToDoorState featuredState,
  }) {
    final featured = featuredState.featured;
    if (featured == null) {
      return const SizedBox.shrink();
    }

    CollectGroup? organisation;
    for (final org in organisationState.organisations) {
      if (org.nameSpace == featured.nameSpace) {
        organisation = org;
        break;
      }
    }
    if (organisation == null) {
      for (final org in organisationState.filteredOrganisations) {
        if (org.nameSpace == featured.nameSpace) {
          organisation = org;
          break;
        }
      }
    }
    if (organisation == null) {
      return const SizedBox.shrink();
    }

    final resolvedOrganisation = organisation;
    return DoorToDoorSuggestionCard(
      featured: featured,
      organisation: resolvedOrganisation,
      onTap: () => _openDoorToDoorGiving(resolvedOrganisation),
    );
  }

  void _openDoorToDoorGiving(CollectGroup organisation) {
    AnalyticsHelper.logEvent(
      eventName: AnalyticsEventName.forYouDoorToDoorSuggestionTapped,
      eventProperties: {
        AnalyticsHelper.organizationNameKey: organisation.orgName,
      },
    );
    context.goNamed(
      Pages.forYouGiving.name,
      extra: ForYouFlowContext(
        source: ForYouEntrySource.favorite,
        selectedOrganisation: organisation,
      ).toMap(),
    );
  }
}
