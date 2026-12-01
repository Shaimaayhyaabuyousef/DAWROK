import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'dart:math' as math;

import '../services/app_auth_service.dart';
import '../services/pending_signup.dart';
import 'citizen_id_verification_screen.dart';
import 'package:first_project/l10n/app_language.dart';

import 'package:first_project/theme/app_theme.dart';
class Splash extends StatefulWidget {
  const Splash({super.key});

  @override
  State<Splash> createState() => _SplashState();
}

class _SplashState extends State<Splash> {
  @override
  void initState() {
    super.initState();
    _continueToApp();
  }

  Future<void> _continueToApp() async {
    await Future<void>.delayed(const Duration(seconds: 2));
    final route = await AppAuthService.instance.destinationForCurrentSession();
    if (!mounted) return;
    // Android may have closed the app while the citizen was on the ID card
    // step of sign-up. Bring them back to that step, not to the login screen.
    if (route == 'onboarding' || route == 'login') {
      final pending = await PendingSignup.instance.load();
      if (!mounted) return;
      if (pending != null) {
        Navigator.pushNamedAndRemoveUntil(context, 'login', (_) => false);
        Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => CitizenIdVerificationScreen(draft: pending),
          ),
        );
        return;
      }
    }
    Navigator.pushNamedAndRemoveUntil(context, route, (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Scaffold(
        body: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [bg(Color(0xfffbfeff)), bg(Colors.white), bg(Color(0xfffcf8ff))],
            ),
          ),
          child: SafeArea(
            child: Center(
              child: LayoutBuilder(
                builder: (context, bounds) {
                  final scale = math.min(
                    bounds.maxWidth / 393,
                    bounds.maxHeight / 786,
                  );
                  return SizedBox(
                    width: 393 * scale,
                    height: 786 * scale,
                    child: FittedBox(
                      child: SizedBox(
                        width: 393,
                        height: 786,
                        child: Stack(
                          alignment: Alignment.topCenter,
                          children: [
                            Positioned(
                              top: 130,
                              child: Container(
                                width: 320,
                                height: 320,
                                decoration: BoxDecoration(
                                  gradient: RadialGradient(
                                    center: Alignment(0, .5),
                                    colors: [
                                      bg(Color(0xffdcf1fc)),
                                      bg(Color(0x00ffffff)),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              top: 190,
                              child: SvgPicture.asset(
                                'assets/images/logo_wordmark.svg',
                                width: 330,
                                semanticsLabel: 'DAWROK',
                              ),
                            ),
                            Positioned(
                              top: 485,
                              child: _Dots([
                                ac(Color(0xFF2196F3)),
                                ac(Color(0xff38bdf8)),
                                ac(Color(0xff10b981)),
                              ]),
                            ),
                            Positioned(
                              top: 544,
                              child: Row(
                                children: [
                                  Text(
                                    tr('VERIFYING SECURE CIVIL IDENTITY...'),
                                    style: TextStyle(
                                      fontSize: 11,
                                      letterSpacing: .5,
                                      color: fg(Color(0xff64748b)),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  SizedBox(width: 5),
                                  Icon(
                                    Icons.sync,
                                    size: 15,
                                    color: fg(Color(0xFF2196F3)),
                                  ),
                                ],
                              ),
                            ),
                            Positioned(
                              bottom: 109,
                              child: _Dots([
                                ac(Color(0xff062367)),
                                ac(Color(0xff00695c)),
                                ac(Color(0xff004568)),
                              ]),
                            ),
                            Positioned(
                              bottom: 76,
                              child: Text(
                                tr('Preparing facility services and appointments...'),
                                style: TextStyle(
                                  fontSize: 14,
                                  color: fg(Color(0xff454656)),
                                ),
                              ),
                            ),
                            Positioned(
                              bottom: 52,
                              child: SizedBox(
                                width: 192,
                                height: 6,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: LinearProgressIndicator(
                                    color: fg(Color(0xff09276a)),
                                    backgroundColor: bg(Color(0xffe2e7fb)),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots(this.colors);
  final List<Color> colors;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final color in colors)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: DecoratedBox(
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            child: const SizedBox.square(dimension: 10),
          ),
        ),
    ],
  );
}
