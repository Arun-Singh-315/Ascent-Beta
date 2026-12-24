import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/actions/open_apps.dart';
import '../../../core/travel/travel_web.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import 'travel_v2_widgets.dart';

/// Full-page Wikipedia-style overview for any place or stop (Screen 4 call).
/// Works cleanly offline using any saved summary + distance from stay/station.
class PlaceInfoScreen extends ConsumerStatefulWidget {
  const PlaceInfoScreen({
    super.key,
    required this.name,
    this.city,
    this.about,
    this.lat,
    this.lon,
    this.anchorName,
    this.anchorLat,
    this.anchorLon,
  });

  final String name;
  final String? city;
  final String? about;
  final double? lat;
  final double? lon;
  final String? anchorName;
  final double? anchorLat;
  final double? anchorLon;

  @override
  ConsumerState<PlaceInfoScreen> createState() => _PlaceInfoScreenState();
}

class _WikiSummary {
  const _WikiSummary({
    required this.extract,
    this.description,
    this.thumbUrl,
    this.pageUrl,
  });
  final String extract;
  final String? description;
  final String? thumbUrl;
  final String? pageUrl;
}

class _PlaceInfoScreenState extends ConsumerState<PlaceInfoScreen> {
  _WikiSummary? _summary;
  bool _loading = true;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final query = widget.name.trim();
    if (query.isEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final slug = Uri.encodeComponent(query.replaceAll(' ', '_'));
      final uri = Uri.https(
        'en.wikipedia.org',
        '/api/rest_v1/page/summary/$slug',
      );
      final raw = await travelJson(uri, const Duration(seconds: 6));
      if (!mounted) return;
      if (raw is Map<String, dynamic>) {
        final data = raw;
        final extract = (data['extract'] as String?)?.trim() ?? '';
        final thumb =
            (data['thumbnail'] as Map<String, dynamic>?)?['source'] as String?;
        final page =
            ((data['content_urls'] as Map<String, dynamic>?)?['mobile']
                    as Map<String, dynamic>?)?['page']
                as String?;
        setState(() {
          _summary = _WikiSummary(
            extract: extract,
            description: (data['description'] as String?)?.trim(),
            thumbUrl: thumb,
            pageUrl: page,
          );
          _loading = false;
        });
      } else {
        setState(() => _loading = false);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _offline = true;
      });
    }
  }

  double? get _distanceKm {
    if (widget.lat == null ||
        widget.lon == null ||
        widget.anchorLat == null ||
        widget.anchorLon == null) {
      return null;
    }
    return haversineKm(
      widget.anchorLat!,
      widget.anchorLon!,
      widget.lat!,
      widget.lon!,
    );
  }

  Future<void> _openMaps() async {
    final q = [
      widget.name,
      widget.city,
    ].whereType<String>().where((s) => s.trim().isNotEmpty).join(', ');
    final uri = Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': widget.lat != null && widget.lon != null
          ? '${widget.lat},${widget.lon}'
          : q,
    });
    final ok = await ref.read(openAppsProvider).view(uri);
    if (!ok && mounted) {
      AscentSnackBar.show(context, message: 'No maps app or browser found.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final dist = _distanceKm;
    final extract = (_summary?.extract.isNotEmpty ?? false)
        ? _summary!.extract
        : (widget.about ?? '');

    return Scaffold(
      backgroundColor: p.page,
      body: SafeArea(
        child: Column(
          children: [
            TravelV2TopBar(backLabel: 'Back', centerLabel: widget.city),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.s20,
                  AppSpace.s12,
                  AppSpace.s20,
                  AppSpace.s24,
                ),
                children: [
                  if (_summary?.thumbUrl != null) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Image.network(
                        _summary!.thumbUrl!,
                        height: 200,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  Text(
                    widget.name,
                    style: AscentTextStyles.screenTitle.copyWith(
                      color: p.ink,
                      fontSize: 28,
                      height: 1.1,
                    ),
                  ),
                  if (_summary?.description != null &&
                      _summary!.description!.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(
                      _summary!.description!,
                      style: AscentTextStyles.meta.copyWith(
                        color: p.soft,
                        fontSize: 13.5,
                      ),
                    ),
                  ],
                  if (dist != null) ...[
                    const SizedBox(height: 14),
                    TravelV2Card(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      borderColor: p.leaf.withValues(alpha: .45),
                      child: Row(
                        children: [
                          Icon(AppIcons.place, size: 18, color: p.leafInk),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              widget.anchorName != null
                                  ? '${formatKmShort(dist)} from ${widget.anchorName}'
                                  : '${formatKmShort(dist)} away',
                              style: AscentTextStyles.body.copyWith(
                                color: p.ink,
                                fontWeight: FontWeight.w600,
                                fontSize: 13.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  TravelV2SectionLabel('About this place'),
                  if (_loading)
                    TravelV2Card(
                      padding: const EdgeInsets.all(20),
                      child: Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: p.soft,
                          ),
                        ),
                      ),
                    )
                  else if (extract.isNotEmpty)
                    TravelV2Card(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        extract,
                        style: AscentTextStyles.body.copyWith(
                          color: p.ink,
                          fontSize: 14.5,
                          height: 1.55,
                        ),
                      ),
                    )
                  else
                    TravelV2Card(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        _offline
                            ? 'You\'re offline right now — connect once to load the full overview for ${widget.name}.'
                            : 'No summary found yet for ${widget.name}. Tap Open in Maps below to explore details.',
                        style: AscentTextStyles.body.copyWith(
                          color: p.soft,
                          fontSize: 14,
                          height: 1.48,
                        ),
                      ),
                    ),
                  if (_summary?.pageUrl != null) ...[
                    const SizedBox(height: 14),
                    TravelV2Button(
                      'Read full article on Wikipedia ›',
                      primary: false,
                      icon: AppIcons.openInNew,
                      onTap: () => ref
                          .read(openAppsProvider)
                          .view(Uri.parse(_summary!.pageUrl!)),
                    ),
                  ],
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.s20,
                12,
                AppSpace.s20,
                16,
              ),
              decoration: BoxDecoration(
                color: p.page,
                border: Border(top: BorderSide(color: p.line)),
              ),
              child: TravelV2Button(
                'Open in Maps',
                icon: AppIcons.place,
                accentLeaf: true,
                onTap: _openMaps,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
