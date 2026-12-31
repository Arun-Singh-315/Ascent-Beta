import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/ticket_sms.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import 'booking_words.dart';
import 'travel_look.dart';

final _planDay = DateFormat('EEE d MMM');

/// Turns spotting tickets in messages on or off, and says what happened.
Future<void> setTicketSms(
  BuildContext context,
  WidgetRef ref, {
  required bool on,
}) async {
  AscentHaptics.selectionClick();
  final s = ref.read(ticketSmsProvider);
  final ok = on ? await s.turnOn() : true;
  if (!on) await s.turnOff();
  ref.invalidate(ticketSmsProvider);
  if (!context.mounted) return;
  AscentSnackBar.show(
    context,
    message: !on
        ? 'Ascent won’t look for tickets in your messages.'
        : ok
        ? 'On. When a ticket message comes, I’ll ask before adding it.'
        : 'Android didn’t allow it. SMS can be allowed in the phone’s settings.',
  );
}

/// "Found in your messages. Add this to your Goa trip?" Shows only when there
/// is something to ask. With [invite], someone with a trip ahead who has
/// never been asked is offered it once.
class TicketFoundCard extends ConsumerStatefulWidget {
  const TicketFoundCard({super.key, this.invite = false});
  final bool invite;

  @override
  ConsumerState<TicketFoundCard> createState() => _TicketFoundCardState();
}

class _TicketFoundCardState extends ConsumerState<TicketFoundCard> {
  // The message usually arrives while another app is open.
  late final _life = AppLifecycleListener(
    onResume: () {
      if (ref.read(ticketSmsProvider).isOn) ref.invalidate(foundTicketProvider);
    },
  );

  @override
  void initState() {
    super.initState();
    _life;
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(ticketSmsProvider);
    if (!s.isOn) {
      if (!widget.invite || s.asked) return const SizedBox.shrink();
      final now = DateTime.now();
      final ahead = (ref.watch(tripsProvider).value ?? const []).any(
        (t) =>
            t.isLive(now) ||
            (!t.ended && (t.trip.startDay?.isAfter(now) ?? false)),
      );
      return ahead ? _invite(context) : const SizedBox.shrink();
    }
    final f = ref.watch(foundTicketProvider).value;
    return f == null ? const SizedBox.shrink() : _found(context, f);
  }

  Widget _found(BuildContext context, FoundTicket f) {
    final d = f.draft, trip = f.trip;
    return _Ask(
      key: const ValueKey('sms_ticket'),
      icon: bookingIcon(d.kind),
      title: trip == null
          ? 'Add this to Travel?'
          : 'Add this to your ${trip.trip.name} trip?',
      sub:
          '${f.headline}, ${_planDay.format(d.start!)}${d.startTimed ? ' at ${bookingTime(d.start!, d.kind)}' : ''}. Found in your messages.',
      yes: 'Yes, add it',
      yesKey: 'sms_add',
      onYes: () {
        AscentHaptics.lightImpact();
        ref.read(sharedTicketsProvider.notifier).put(text: f.body, sms: f.id);
        context.open(
          '/travel/scan?share=1${trip == null ? '' : '&id=${trip.id}'}',
        );
      },
      no: 'No',
      noKey: 'sms_skip',
      onNo: () async {
        AscentHaptics.selectionClick();
        final s = ref.read(ticketSmsProvider);
        await s.done(f.id);
        ref.invalidate(foundTicketProvider);
        if (!context.mounted) return;
        AscentSnackBar.undo(
          context,
          message: 'Left out',
          onUndo: () async {
            await s.undone(f.id);
            ref.invalidate(foundTicketProvider);
          },
        );
      },
    );
  }

  Widget _invite(BuildContext context) => _Ask(
    key: const ValueKey('sms_invite'),
    icon: AppIcons.chatText,
    title: 'Shall I watch for ticket messages?',
    sub:
        'When a train, flight, bus or hotel SMS comes, I’ll ask if it belongs to your trip. Read only on this phone.',
    yes: 'Yes, watch',
    yesKey: 'sms_on',
    onYes: () => setTicketSms(context, ref, on: true),
    no: 'No thanks',
    noKey: 'sms_off',
    onNo: () => setTicketSms(context, ref, on: false),
  );
}

class _Ask extends StatelessWidget {
  const _Ask({
    super.key,
    required this.icon,
    required this.title,
    required this.sub,
    required this.yes,
    required this.yesKey,
    required this.onYes,
    required this.no,
    required this.noKey,
    required this.onNo,
  });
  final IconData icon;
  final String title, sub, yes, yesKey, no, noKey;
  final VoidCallback onYes, onNo;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpace.s12),
    child: TravelNote(
      tone: TravelTone.honey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 24, color: context.travel.honeyInk),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: travelStrong(context)),
                    const SizedBox(height: 2),
                    Text(sub, style: travelSmall(context)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              TravelChip(yes, key: ValueKey(yesKey), on: true, onTap: onYes),
              TravelChip(no, key: ValueKey(noKey), onTap: onNo),
            ],
          ),
        ],
      ),
    ),
  );
}
