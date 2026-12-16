import 'dart:ui';
import 'package:flutter/material.dart';

import 'core/services/caregiver_service_locator.dart';
import 'core/theme/liquid_glass.dart';
import 'features/authentication/caregiver_login_screen.dart';
import 'features/safety/caregiver_safety_view.dart';

const _forest = Color(0xFF174D43);
const _mint = Color(0xFFE7F3EC);
const _ink = Color(0xFF1D2C27);
const _muted = Color(0xFF64748B);
const _line = Color(0xFFE2E8F0);

class CaregiverDashboard extends StatefulWidget {
  const CaregiverDashboard({super.key});

  @override
  State<CaregiverDashboard> createState() => _CaregiverDashboardState();
}

class _CaregiverDashboardState extends State<CaregiverDashboard> {
  int _selectedTab = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: GlassAtmosphere(
        isDark: false,
        child: SafeArea(
          child: IndexedStack(
            index: _selectedTab,
            children: [
              _DashboardHome(
                onOpenProfile: () => _selectTab(1),
              ),
              const _ProfilePage(),
            ],
          ),
        ),
      ),
      bottomNavigationBar: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.92),
              border: Border(
                top: BorderSide(
                  color: Colors.white.withValues(alpha: 0.9),
                  width: 1.2,
                ),
              ),
            ),
            child: NavigationBar(
              selectedIndex: _selectedTab,
              onDestinationSelected: _selectTab,
              backgroundColor: Colors.transparent,
              indicatorColor: _mint,
              elevation: 0,
              height: 74,
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.grid_view_rounded, size: 26),
                  selectedIcon: Icon(Icons.grid_view_rounded, size: 26),
                  label: 'Home',
                ),
                NavigationDestination(
                  icon: Icon(Icons.person_outline_rounded, size: 26),
                  selectedIcon: Icon(Icons.person_rounded, size: 26),
                  label: 'Profile',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _selectTab(int index) {
    setState(() => _selectedTab = index);
  }
}

class _DashboardHome extends StatelessWidget {
  const _DashboardHome({required this.onOpenProfile});

  final VoidCallback onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final user = CaregiverServiceLocator.instance.authRepository.currentUser;
    final firstName = user?.fullName.isNotEmpty == true
        ? user!.fullName.split(' ').first
        : 'Caregiver';
    final initial = firstName.isNotEmpty ? firstName[0].toUpperCase() : 'W';

    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Good morning'
        : hour < 17
            ? 'Good afternoon'
            : 'Good evening';

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 850;
        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: wide ? 36 : 18,
            vertical: 18,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 960),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: _forest,
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: const Icon(
                          Icons.shield_rounded,
                          size: 26,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Wing',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: _ink,
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.4,
                              ),
                            ),
                            Text(
                              'CAREGIVER PORTAL',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: _muted,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.2,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Tooltip(
                        message: 'View profile',
                        child: InkWell(
                          onTap: onOpenProfile,
                          customBorder: const CircleBorder(),
                          child: CircleAvatar(
                            radius: 23,
                            backgroundColor: _mint,
                            child: Text(
                              initial,
                              style: const TextStyle(
                                color: _forest,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text(
                    '$greeting, $firstName',
                    style: const TextStyle(
                      color: _ink,
                      fontSize: 30,
                      height: 1.15,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.8,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Monitor safety, manage safe zones & landmarks, and send messages in real time.',
                    style: TextStyle(
                      color: _muted,
                      fontSize: 16,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 22),
                  const CaregiverSafetySection(),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ProfilePage extends StatelessWidget {
  const _ProfilePage();

  @override
  Widget build(BuildContext context) {
    final user = CaregiverServiceLocator.instance.authRepository.currentUser;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 28, 20, 26),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'WING CAREGIVER',
                  style: TextStyle(
                    color: _forest,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.3,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Your Profile',
                  style: TextStyle(
                    color: _ink,
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.8,
                  ),
                ),
                const SizedBox(height: 20),
                if (user != null) ...[
                  _ProfileDetail(
                    icon: Icons.badge_outlined,
                    title: 'Caregiver Name',
                    value: user.fullName,
                  ),
                  _ProfileDetail(
                    icon: Icons.email_outlined,
                    title: 'Email Address',
                    value: user.email,
                  ),
                  if (user.phone != null && user.phone!.isNotEmpty)
                    _ProfileDetail(
                      icon: Icons.phone_outlined,
                      title: 'Phone Number',
                      value: user.phone!,
                    ),
                  const _ProfileDetail(
                    icon: Icons.verified_user_outlined,
                    title: 'Role',
                    value: 'Authorized Wing Caregiver',
                  ),
                ] else
                  const _ProfileDetail(
                    icon: Icons.person_outline_rounded,
                    title: 'Account',
                    value: 'Not signed in',
                  ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFDC2626),
                      side: const BorderSide(
                          color: Color(0xFFFECACA), width: 1.5),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: const Icon(Icons.logout_rounded),
                    label: const Text(
                      'Sign Out',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    onPressed: () async {
                      await CaregiverServiceLocator.instance.authRepository
                          .logout();
                      if (!context.mounted) return;
                      Navigator.of(context).pushAndRemoveUntil(
                        MaterialPageRoute(
                            builder: (_) => const CaregiverLoginScreen()),
                        (route) => false,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileDetail extends StatelessWidget {
  const _ProfileDetail({
    required this.icon,
    required this.title,
    required this.value,
  });

  final IconData icon;
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: _line),
        ),
        child: ListTile(
          leading: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: _mint,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: _forest, size: 22),
          ),
          title: Text(
            title,
            style: const TextStyle(
              color: _muted,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: Text(
            value,
            style: const TextStyle(
              color: _ink,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}
