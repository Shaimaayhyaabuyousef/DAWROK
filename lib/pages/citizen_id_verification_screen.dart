import '../services/local_card_check.dart';
import '../services/citizen_identity_service.dart';

import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'id_card_camera_screen.dart';
import '../services/pending_signup.dart';
import 'package:image_picker/image_picker.dart' show XFile;

import '../models/citizen_registration_draft.dart';
import 'citizen_pin_setup_screen.dart';
import 'package:first_project/l10n/app_language.dart';

import 'package:first_project/theme/app_theme.dart';
Color get _primary => ac(Color(0xFF2196F3));
Color get _ink => fg(Color(0xFF475870));

/// Step 2 checks the front of the card locally before opening PIN setup.
class CitizenIdVerificationScreen extends StatefulWidget {
  const CitizenIdVerificationScreen({super.key, this.draft, this.scanCard});

  /// Data received from step 1; optional for resuming an existing account.
  final CitizenRegistrationDraft? draft;

  /// Replaces the ML Kit scanner in tests. Returns the cropped card image,
  /// or null when the user cancels.
  final Future<XFile?> Function()? scanCard;

  @override
  State<CitizenIdVerificationScreen> createState() =>
      _CitizenIdVerificationScreenState();
}

class _CitizenIdVerificationScreenState
    extends State<CitizenIdVerificationScreen> {
  // The card is photographed inside the app (IdCardCameraScreen). The
  // external document scanner opened another app, and Android could close
  // DAWROK meanwhile, which sent the citizen back to the login screen.
  Future<XFile?> _takeCardPhoto() async {
    final shot = await Navigator.of(context).push<IdCardShot>(
      MaterialPageRoute(builder: (_) => const IdCardCameraScreen()),
    );
    _mlNumber = shot?.number;
    return shot == null
        ? null
        : XFile.fromData(shot.image, name: 'id-card.jpg', mimeType: 'image/jpeg');
  }

  /// The ID number Google ML Kit read on the last photo, if any.
  String? _mlNumber;

  @override
  void initState() {
    super.initState();
    final draft = widget.draft;
    if (draft != null) PendingSignup.instance.save(draft);
  }

  Uint8List? _preview;
  String? _error;
  bool _busy = false;
  bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  CardCheck? _result;

  Future<void> _checkFile(XFile file) async {
    final length = await file.length();
    if (!mounted) return;
    if (length <= 0 || length > 5 * 1024 * 1024) {
      setState(() => _error = 'Choose an image smaller than 5 MB.');
      return;
    }
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    setState(() => _preview = bytes);
    final expected =
        widget.draft?.nationalId ??
        await CitizenIdentityService.instance.savedNationalId();
    final result = await readLocalCard(bytes, expected, mlNumber: _mlNumber);
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    setState(() => _result = result);
    if (result == CardCheck.match) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => CitizenPinSetupScreen(draft: widget.draft),
        ),
      );
    }
  }

  Future<void> _scan() async {
    if (_busy || !_supported) return;
    setState(() {
      _busy = true;
      _result = null;
      _error = null;
      _preview = null;
    });
    _mlNumber = null;
    try {
      final card = await (widget.scanCard ?? _takeCardPhoto)();
      if (card != null && mounted) await _checkFile(card);
    } on PlatformException catch (e) {
      debugPrint('ID card photo failed: ${e.code}');
      if (mounted)
        setState(
          () => _error = 'Could not complete the local check. Please try again.',
        );
    } catch (_) {
      if (mounted)
        setState(
          () =>
              _error = 'Could not complete the local check. Please try again.',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _message {
    if (!_supported)
      return 'Please use the Android app for the on-device card check.';
    if (_error != null) return _error!;
    if (_busy) return 'Checking on this device…';
    return switch (_result) {
      CardCheck.different =>
        'The number differs from step 1. Check the number or retake the photo.',
      CardCheck.layout => 'Could not recognize the card layout. Photograph the full front upright, filling the frame.',
      CardCheck.unreadable => 'Could not read one clear nine-digit ID. Retake the photo without glare.',
      CardCheck.match => 'Card layout and ID number matched.',
      null => 'Photograph the front of your card inside the frame on the camera screen.',
    };
  }

  Future<void> _back() async {
    await PendingSignup.instance.clear();
    if (!mounted) return;
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      await FirebaseAuth.instance.signOut();
      if (!mounted) return;
      Navigator.of(context).pushNamedAndRemoveUntil('login', (_) => false);
    }
  }

  Widget _pill() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
      decoration: BoxDecoration(
        color: bg(Color(0xFFD7EFFB)),
        borderRadius: BorderRadius.circular(28),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.verified_user_outlined,
            color: fg(Color(0xFF00699B)),
            size: 19,
          ),
          SizedBox(width: 6),
          Text(
            tr('Step 2 of 3: Verification'),
            style: TextStyle(
              color: fg(Color(0xFF00699B)),
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _progress() {
    return Row(
      children: List.generate(
        3,
        (i) => Container(
          width: 25,
          height: 7,
          margin: const EdgeInsetsDirectional.only(start: 4),
          decoration: BoxDecoration(
            color: i < 2 ? _primary : bg(Color(0xFFCFEAF7)),
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      ),
    );
  }

  Widget _photoArea() {
    return Container(
      height: 240,
      decoration: BoxDecoration(
        color: bg(Color(0xFF081D2B)),
        borderRadius: BorderRadius.circular(20),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_preview != null)
            Image.memory(
              _preview!,
              fit: BoxFit.contain,
              gaplessPlayback: false,
              errorBuilder: (_, error, stack) => Center(
                child: Icon(Icons.broken_image, color: fg(Colors.white)),
              ),
            )
          else
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.badge_outlined, size: 82, color: fg(Color(0xFFB9DEFA))),
                SizedBox(height: 8),
                Text(
                  tr('Front of identity card'),
                  style: TextStyle(color: fg(Colors.white), fontSize: 16),
                ),
              ],
            ),
          PositionedDirectional(
            top: 14,
            start: 13,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: bg(Colors.white),
                borderRadius: BorderRadius.circular(25),
              ),
              child: Text(
                tr('On-device visual check'),
                style: TextStyle(
                  color: fg(Color(0xFF14527A)),
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          PositionedDirectional(
            bottom: 13,
            start: 16,
            end: 16,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: bg(Color(0xCC000000)),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Text(
                tr('Avoid glare and direct reflections'),
                textAlign: TextAlign.center,
                style: TextStyle(color: fg(Colors.white), fontSize: 13),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _photoButton(
    String label,
    IconData icon,
    VoidCallback tap, {
    bool filled = false,
  }) {
    return Expanded(
      child: SizedBox(
        height: 52,
        child: OutlinedButton.icon(
          onPressed: _busy || !_supported ? null : tap,
          icon: Icon(icon, size: 22),
          label: Text(tr(label), style: const TextStyle(fontSize: 14)),
          style: OutlinedButton.styleFrom(
            foregroundColor: filled ? fg(Color(0xFF00699B)) : _ink,
            backgroundColor: filled ? bg(Color(0xFFDFF5FF)) : bg(Colors.white),
            side: BorderSide(color: bd(Color(0xFFE9F0F4))),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(30),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bg(Colors.white),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsetsDirectional.fromSTEB(24, 8, 24, 26),
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: IconButton(
                onPressed: _busy ? null : _back,
                icon: Icon(
                  Icons.arrow_back_ios_new,
                  size: 27,
                  color: fg(Colors.black),
                ),
              ),
            ),
            const SizedBox(height: 24),
            Row(children: [_pill(), const Spacer(), _progress()]),
            const SizedBox(height: 19),
            Text(
              tr('Scan ID Document'),
              style: TextStyle(fontSize: 30, color: _primary),
            ),
            const SizedBox(height: 9),
            Text(
              tr('Photograph the front of your Palestinian ID inside the frame. Keep the title, number and field labels clear and free of glare.'),
              style: TextStyle(color: _ink, fontSize: 15, height: 1.45),
            ),
            const SizedBox(height: 22),
            _photoArea(),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: bg(Colors.white),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: bd(Color(0xFFF2F4F6))),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x0C000000),
                    blurRadius: 5,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Card layout and ID number'),
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  if (_busy) const LinearProgressIndicator(),
                  Semantics(liveRegion: true, child: Text(tr(_message))),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                _photoButton(
                  'Scan card',
                  Icons.document_scanner_outlined,
                  _scan,
                  filled: true,
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              tr('Your photo is processed on this device. A visual match opens PIN setup; it does not certify the document or its holder.'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: _ink),
            ),
          ],
        ),
      ),
    );
  }
}
