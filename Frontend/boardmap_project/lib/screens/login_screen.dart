import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../design/tokens.dart';
import '../widgets/auth_decor.dart';

import 'package:boardmap_project/screens/renter_home_screen.dart';
import 'package:boardmap_project/screens/owner_home_screen.dart';
import 'package:boardmap_project/screens/admin_home_screen.dart';
import 'package:boardmap_project/screens/server_settings_screen.dart';
import 'package:boardmap_project/services/api_service.dart';
import 'package:boardmap_project/theme_controller.dart';

const Color _green = BmColors.primary;
const Color _deepGreen = BmColors.primaryDark;
const Color _errorRed = BmColors.error;
const Color _successGreen = BmColors.success;

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.startInRegister = false});
  final bool startInRegister;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  // Form-side colors follow the theme so text stays readable in light and dark mode.
  // (The photo panel keeps its fixed navy overlays.)
  Color get _accent => authAccent(context);
  Color get _onAccent => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFF0B1F36)
      : Colors.white;

  final _formKey = GlobalKey<FormState>();

  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _contactController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _hidePassword = true;
  bool _hideConfirmPassword = true;
  bool _createAccount = false;
  bool _acceptTerms = false;
  bool _isLoading = false;
  bool _roleConfirmed = false;
  String? _successMessage;

  String? _selectedRole;

  bool get _passwordsMatch =>
      _confirmPasswordController.text.isNotEmpty &&
      _confirmPasswordController.text == _passwordController.text;

  @override
  void initState() {
    super.initState();
    _createAccount = widget.startInRegister;
    // Revalidate confirmation when either password changes.
    _passwordController.addListener(_onPasswordChanged);
    _confirmPasswordController.addListener(_onConfirmPasswordChanged);
  }

  void _onPasswordChanged() {
    if (!mounted) return;

    // Refresh the live match indicator and any existing confirmation error.
    if (_createAccount && _confirmPasswordController.text.isNotEmpty) {
      _formKey.currentState?.validate();
    }

    setState(() {});
  }

  void _onConfirmPasswordChanged() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void dispose() {
    _passwordController.removeListener(_onPasswordChanged);
    _confirmPasswordController.removeListener(_onConfirmPasswordChanged);

    _firstNameController.dispose();
    _lastNameController.dispose();
    _emailController.dispose();
    _contactController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();

    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;
    if (_createAccount && !_acceptTerms) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please agree to the terms and privacy policy.'),
        ),
      );
      return;
    }

    setState(() => _isLoading = true);
    try {
      if (_createAccount) {
        await BoardMapApi.instance.register(
          fullName:
              '${_firstNameController.text.trim()} ${_lastNameController.text.trim()}',
          email: _emailController.text.trim(),
          password: _passwordController.text,
          role: _selectedRole!,
          contactNumber: _contactController.text.trim(),
        );
        if (!mounted) return;
        setState(() {
          _isLoading = false;
          _createAccount = false;
          _roleConfirmed = false;
          _successMessage = 'Account created successfully. Sign in with your email and password.';
          _passwordController.clear();
          _confirmPasswordController.clear();
        });
        return;
      }
      final session = await BoardMapApi.instance.login(
        _emailController.text.trim(),
        _passwordController.text,
      );
      if (!mounted) return;
      setState(() => _isLoading = false);
      final user = session['user'] as Map<String, dynamic>;
      _openDashboard(user['role'] as String? ?? 'renter');
    } catch (error) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  void _openDashboard(String role) {
    final Widget homeScreen = switch (role) {
      'admin' => const AdminHomeScreen(),
      'owner' => const OwnerHomeScreen(),
      _ => const RenterHomeScreen(),
    };
    Navigator.of(context)
        .pushReplacement(MaterialPageRoute<void>(builder: (_) => homeScreen));
  }

  String? _required(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'This field is required.';
    }
    return null;
  }

  String? _validEmail(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please enter your email address.';
    }

    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value.trim())) {
      return 'Enter a valid email address.';
    }

    return null;
  }

  String? _validContactNumber(String? value) {
    final number = (value ?? '').trim();
    if (number.isEmpty) return 'Enter a contact number.';
    final digits = number.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 7 || !RegExp(r'^[+0-9() .-]+$').hasMatch(number)) {
      return 'Use 7 or more digits; spaces, +, and hyphens are okay.';
    }
    return null;
  }

  String? _validPassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'Please enter a password.';
    }

    if (value.length < 8) {
      return 'Use at least 8 characters.';
    }

    return null;
  }

  String? _validConfirmPassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'Please confirm your password.';
    }

    if (value != _passwordController.text) {
      return 'Passwords do not match.';
    }

    return null;
  }

  Widget _buildPromoPanel({bool compact = false}) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.asset(
          'lib/assets/images/cabadbaran_city.png',
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [Color(0xFF1F4E7A), _deepGreen, Color(0xFF0B1F36)],
              ),
            ),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [
                _deepGreen.withValues(alpha: 0.85),
                _green.withValues(alpha: 0.55),
                _green.withValues(alpha: 0.15),
                Colors.transparent,
              ],
              stops: const [0.0, 0.35, 0.70, 1.0],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            compact ? 25 : 58,
            compact ? 12 : 20,
            compact ? 25 : 48,
            compact ? 12 : 18,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Image.asset(
                'lib/assets/images/cbr_boardmap_logo.png',
                width: compact ? 105 : 145,
                height: compact ? 64 : 120,
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) => Text(
                  'CBR BoardMap',
                  style: TextStyle(
                    fontFamily: 'Roboto',
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                'BoardMap',
                style: TextStyle(
                  fontFamily: 'Roboto',
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: compact ? 18 : 22,
                ),
              ),
              SizedBox(height: compact ? 5 : 20),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white70),
                  borderRadius: BorderRadius.circular(30),
                  color: _deepGreen.withValues(alpha: .30),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.location_on,
                      color: Colors.white,
                      size: 21,
                    ),
                    const SizedBox(width: 7),
                    Text(
                      'CABADBARAN CITY',
                      style: TextStyle(
                        fontFamily: 'Roboto',
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        letterSpacing: .4,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: compact ? 8 : 24),
              Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: 'Find your place.\n'),
                    TextSpan(
                      text: 'Plan your future.',
                      style: TextStyle(
                        color: const Color(0xFF7FE0D6),
                        shadows: [
                          Shadow(
                            color: Colors.black.withValues(alpha: .35),
                            blurRadius: 4,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                style: TextStyle(
                  fontFamily: 'Roboto',
                  fontSize: compact ? 24 : 39,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1.1,
                  color: Colors.white,
                  shadows: const [
                    Shadow(
                      color: Colors.black54,
                      blurRadius: 4,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
              ),
              SizedBox(height: compact ? 7 : 16),
              Text(
                compact ? 'Discover boarding houses in Cabadbaran City.' : 'Discover boarding houses with a smarter,\nmap-based way to explore your next home.',
                style: TextStyle(
                  fontFamily: 'Roboto',
                  color: Colors.white,
                  fontSize: compact ? 13 : 15,
                  height: 1.6,
                  fontWeight: FontWeight.w500,
                  shadows: const [Shadow(color: Colors.black87, blurRadius: 3)],
                ),
              ),
              if (!compact) ...[
                const SizedBox(height: 28),
                _feature(
                  Icons.home_work_outlined,
                  'Explore Locations',
                  'Find the best boarding houses\nnear you.',
                  compact,
                ),
                const SizedBox(height: 13),
                _feature(
                  Icons.map_outlined,
                  'View on Map',
                  'Easily search and explore\nCabadbaran City.',
                  compact,
                ),
                const SizedBox(height: 13),
                _feature(
                  Icons.star_outline,
                  'Make Better Choices',
                  'Plan your stay with confidence.',
                  compact,
                ),
                const Spacer(),
                Container(
                  height: 1,
                  width: compact ? 200 : 280,
                  color: Colors.white.withValues(alpha: .65),
                ),
                const SizedBox(height: 15),
                Row(
                  children: [
                    const Icon(
                      Icons.location_on,
                      color: Color(0xFF7FE0D6),
                      size: 23,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Cabadbaran City, Agusan del Norte',
                        style: TextStyle(
                          fontFamily: 'Roboto',
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          shadows: const [
                            Shadow(color: Colors.black, blurRadius: 3),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _feature(
    IconData icon,
    String title,
    String description,
    bool compact,
  ) {
    return Row(
      children: [
        Container(
          width: compact ? 48 : 70,
          height: compact ? 48 : 70,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: _green.withValues(alpha: .85),
            border: Border.all(color: Colors.white.withValues(alpha: .25)),
          ),
          child: Icon(icon, color: Colors.white, size: compact ? 25 : 34),
        ),
        SizedBox(width: compact ? 12 : 18),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontFamily: 'Roboto',
                  color: Colors.white,
                  fontSize: compact ? 13 : 15,
                  fontWeight: FontWeight.w700,
                  shadows: const [Shadow(color: Colors.black87, blurRadius: 3)],
                ),
              ),
              const SizedBox(height: 3),
              Text(
                description,
                style: TextStyle(
                  fontFamily: 'Roboto',
                  color: Colors.white,
                  fontSize: compact ? 11 : 12,
                  height: 1.4,
                  shadows: const [Shadow(color: Colors.black87, blurRadius: 3)],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFormPanel({bool compact = false}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final colors = Theme.of(context).colorScheme;
        // Reduce spacing when the available height is limited.
        final bool tight = constraints.maxHeight < 760;
        if (_createAccount && !_roleConfirmed) {
          return _buildRoleSelectionPanel(compact: compact || tight);
        }
        final double horizontalPadding = compact ? 18 : (tight ? 22 : 36);
        final double cardPadding = compact ? 22 : (tight ? 24 : 32);
        final double fieldGap = tight ? 12 : 14;

        final formContent = AuthCard(
          padding: EdgeInsets.all(cardPadding),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    _headerIcon(
                      _createAccount
                          ? Icons.person_add_alt_1_rounded
                          : Icons.lock_person_outlined,
                      size: 50,
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: _accent.withValues(alpha: .10),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: _accent.withValues(alpha: .28),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.verified_user_outlined,
                            color: _accent,
                            size: 15,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _createAccount ? 'STEP 2 OF 2' : 'SECURE LOGIN',
                            style: TextStyle(
                              fontFamily: 'Roboto',
                              color: _accent,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              letterSpacing: .6,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                SizedBox(height: tight ? 16 : 22),
                Text(
                  _createAccount ? 'Create your account' : 'Welcome back!',
                  style: TextStyle(
                    fontFamily: 'Roboto',
                    fontSize: compact ? 27 : (tight ? 28 : 32),
                    height: 1.15,
                    color: colors.onSurface,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -.8,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _createAccount
                      ? 'Join BoardMap and discover your next home.'
                      : 'Sign in to continue exploring BoardMap.',
                  style: TextStyle(
                    fontFamily: 'Roboto',
                    fontSize: 14,
                    color: colors.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
                if (!_createAccount) ...[
                  SizedBox(height: tight ? 12 : 16),
                  const Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      AuthTrustChip(
                        icon: Icons.verified_outlined,
                        label: 'Admin-reviewed listings',
                      ),
                      AuthTrustChip(
                        icon: Icons.location_on_outlined,
                        label: 'Map search',
                      ),
                    ],
                  ),
                ],
                if (_successMessage case final success?) ...[
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: _successGreen.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _successGreen.withValues(alpha: .4),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.check_circle_rounded,
                          color: _successGreen,
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            success,
                            style: TextStyle(
                              fontFamily: 'Roboto',
                              fontSize: 13,
                              color: colors.onSurface,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                SizedBox(height: tight ? 20 : 26),

                if (_createAccount) ...[
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                    decoration: BoxDecoration(
                      color: _accent.withValues(alpha: .08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _accent.withValues(alpha: .25)),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _selectedRole == 'owner'
                              ? Icons.home_work_outlined
                              : Icons.search_rounded,
                          color: _accent,
                          size: 19,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _selectedRole == 'owner'
                                ? 'Owner account'
                                : 'Renter account',
                            style: TextStyle(
                              fontFamily: 'Roboto',
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: colors.onSurface,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () =>
                              setState(() => _roleConfirmed = false),
                          style: TextButton.styleFrom(foregroundColor: _accent),
                          child: const Text(
                            'Change',
                            style: TextStyle(
                              fontFamily: 'Roboto',
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: fieldGap + 2),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _inputField(
                          controller: _firstNameController,
                          label: 'First name',
                          icon: Icons.person_outline_rounded,
                          validator: _required,
                          requiredField: true,
                          compact: compact || tight,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _inputField(
                          controller: _lastNameController,
                          label: 'Last name',
                          icon: Icons.person_outline_rounded,
                          validator: _required,
                          requiredField: true,
                          compact: compact || tight,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: fieldGap),
                ],

                _inputField(
                  controller: _emailController,
                  label: _createAccount ? 'Email address' : 'Email or username',
                  icon: Icons.mail_outline_rounded,
                  validator: _createAccount ? _validEmail : _required,
                  requiredField: _createAccount,
                  compact: compact || tight,
                ),
                SizedBox(height: fieldGap),

                if (_createAccount) ...[
                  _inputField(
                    controller: _contactController,
                    label: 'Contact number',
                    icon: Icons.phone_outlined,
                    validator: _validContactNumber,
                    requiredField: true,
                    compact: compact || tight,
                  ),
                  SizedBox(height: fieldGap),
                ],

                _inputField(
                  controller: _passwordController,
                  label: 'Password',
                  icon: Icons.lock_outline_rounded,
                  obscure: _hidePassword,
                  validator: _validPassword,
                  requiredField: _createAccount,
                  compact: compact || tight,
                  suffix: IconButton(
                    tooltip: _hidePassword ? 'Show password' : 'Hide password',
                    onPressed: () {
                      setState(() {
                        _hidePassword = !_hidePassword;
                      });
                    },
                    icon: Icon(
                      _hidePassword
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      color: colors.onSurfaceVariant,
                      size: 21,
                    ),
                  ),
                ),

                if (_createAccount) ...[
                  SizedBox(height: fieldGap),
                  _inputField(
                    controller: _confirmPasswordController,
                    label: 'Confirm password',
                    icon: Icons.lock_reset_rounded,
                    obscure: _hideConfirmPassword,
                    validator: _validConfirmPassword,
                    requiredField: true,
                    compact: compact || tight,
                    showLiveValidation: true,
                    suffix: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_passwordsMatch)
                          const Icon(
                            Icons.check_circle_rounded,
                            color: _successGreen,
                            size: 20,
                          ),
                        IconButton(
                          tooltip: _hideConfirmPassword
                              ? 'Show password'
                              : 'Hide password',
                          onPressed: () {
                            setState(() {
                              _hideConfirmPassword = !_hideConfirmPassword;
                            });
                          },
                          icon: Icon(
                            _hideConfirmPassword
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            color: colors.onSurfaceVariant,
                            size: 21,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        _passwordsMatch
                            ? Icons.check_circle_outline_rounded
                            : Icons.info_outline_rounded,
                        size: 16,
                        color: _passwordsMatch
                            ? _successGreen
                            : colors.onSurfaceVariant,
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          _passwordController.text.isEmpty ||
                                  _confirmPasswordController.text.isEmpty
                              ? 'Use at least 8 characters and confirm your password.'
                              : _passwordsMatch
                              ? 'Your passwords match.'
                              : 'Your passwords do not match yet.',
                          style: TextStyle(
                            fontFamily: 'Roboto',
                            fontSize: 12.5,
                            height: 1.5,
                            color: _passwordsMatch
                                ? _successGreen
                                : colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Theme(
                    data: Theme.of(context).copyWith(
                      checkboxTheme: CheckboxThemeData(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(5),
                        ),
                      ),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: CheckboxListTile(
                        value: _acceptTerms,
                        onChanged: (value) {
                          setState(() {
                            _acceptTerms = value ?? false;
                          });
                        },
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        activeColor: _accent,
                        checkColor: _onAccent,
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        title: Text.rich(
                          TextSpan(
                            style: TextStyle(
                              fontFamily: 'Roboto',
                              fontSize: 13,
                              color: colors.onSurface,
                            ),
                            children: [
                              const TextSpan(text: 'I agree to the '),
                              TextSpan(
                                text: 'Terms',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: _accent,
                                ),
                              ),
                              const TextSpan(text: ' and '),
                              TextSpan(
                                text: 'Privacy Policy',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: _accent,
                                ),
                              ),
                              const TextSpan(text: '.'),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ] else ...[
                  // Wraps onto two lines on narrow phones instead of overflowing.
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (!kIsWeb) // the web app always uses its own server; only the phone app needs this
                        TextButton.icon(
                          onPressed: () => ServerSettingsScreen.open(context),
                          style: TextButton.styleFrom(
                            foregroundColor: colors.onSurfaceVariant,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                          ),
                          icon: const Icon(Icons.dns_outlined, size: 16),
                          label: const Text(
                            'Server settings',
                            style: TextStyle(
                              fontFamily: 'Roboto',
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      TextButton(
                        onPressed: _showForgotPassword,
                        style: TextButton.styleFrom(
                          foregroundColor: _accent,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                        ),
                        child: const Text(
                          'Forgot password?',
                          style: TextStyle(
                            fontFamily: 'Roboto',
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],

                SizedBox(height: tight ? 14 : 20),

                AuthGradientButton(
                  onPressed: _isLoading ? null : _submit,
                  child: _isLoading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              _createAccount
                                  ? Icons.person_add_alt_1_rounded
                                  : Icons.login_rounded,
                              size: 19,
                            ),
                            const SizedBox(width: 10),
                            Text(_createAccount ? 'Create account' : 'Sign in'),
                            const SizedBox(width: 8),
                            const Icon(Icons.arrow_forward_rounded, size: 17),
                          ],
                        ),
                ),

                SizedBox(height: tight ? 16 : 22),

                Row(
                  children: [
                    const Expanded(child: Divider()),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        _createAccount
                            ? 'ALREADY REGISTERED?'
                            : 'NEW TO BOARDMAP?',
                        style: TextStyle(
                          fontFamily: 'Roboto',
                          color: colors.onSurfaceVariant,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: .8,
                        ),
                      ),
                    ),
                    const Expanded(child: Divider()),
                  ],
                ),

                SizedBox(height: tight ? 16 : 22),

                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: OutlinedButton(
                    onPressed: _toggleForm,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _accent,
                      backgroundColor: _accent.withValues(alpha: .05),
                      side: BorderSide(
                        color: _accent.withValues(alpha: .55),
                        width: 1.4,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          _createAccount
                              ? Icons.login_rounded
                              : Icons.person_add_alt_1_rounded,
                          size: 19,
                        ),
                        const SizedBox(width: 9),
                        Text(
                          _createAccount
                              ? 'Back to sign in'
                              : 'Create an account',
                          style: const TextStyle(
                            fontFamily: 'Roboto',
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                SizedBox(height: tight ? 16 : 22),

                Center(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.shield_outlined, color: _accent, size: 15),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'BoardMap • Cabadbaran City',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'Roboto',
                            color: colors.onSurfaceVariant,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );

        // On compact screens, scrolling prevents keyboard and height overflow.
        final double verticalPadding = compact ? 24 : (tight ? 14 : 24);
        return AuthBackdrop(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: horizontalPadding,
              vertical: verticalPadding,
            ),
            child: ConstrainedBox(
              // Center the card vertically on desktop when it fits.
              constraints: BoxConstraints(
                minHeight: constraints.hasBoundedHeight
                    ? constraints.maxHeight - verticalPadding * 2
                    : 0,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: compact ? 440 : 480),
                  child: formContent,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _toggleForm() {
    FocusScope.of(context).unfocus();

    setState(() {
      _successMessage = null;
      _createAccount = !_createAccount;
      _acceptTerms = false;
      _selectedRole = null;
      _roleConfirmed = false;
      _hidePassword = true;
      _hideConfirmPassword = true;

      // Avoid carrying validation messages into the other form.
      _firstNameController.clear();
      _lastNameController.clear();
      _emailController.clear();
      _contactController.clear();
      _passwordController.clear();
      _confirmPasswordController.clear();
    });

    _formKey.currentState?.reset();
  }

  Widget _buildRoleSelectionPanel({bool compact = false}) {
    final colors = Theme.of(context).colorScheme;
    return AuthBackdrop(
      child: Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(compact ? 18 : 28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: AuthCard(
              padding: EdgeInsets.all(compact ? 22 : 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(child: _headerIcon(Icons.map_rounded, size: 58)),
                  const SizedBox(height: 16),
                  Text(
                    'How will you use BoardMap?',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'Roboto',
                      fontSize: compact ? 23 : 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -.5,
                      color: colors.onSurface,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Choose the account that fits what you need. You can continue to the matching sign-up form next.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'Roboto',
                      fontSize: 14,
                      color: colors.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 22),
                  _roleCards(compact: compact),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 180),
                    child: _selectedRole == null
                        ? const SizedBox(width: double.infinity)
                        : Padding(
                            padding: const EdgeInsets.only(top: 14),
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: _accent.withValues(alpha: .08),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: _accent.withValues(alpha: .25),
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    Icons.info_outline_rounded,
                                    size: 18,
                                    color: _accent,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      _selectedRole == 'renter'
                                          ? 'Find boarding houses, explore map locations, compare prices, save favorites, and contact owners.'
                                          : 'Add and manage properties, update availability, respond to renter inquiries, and review listing status.',
                                      style: TextStyle(
                                        fontFamily: 'Roboto',
                                        fontSize: 13,
                                        color: colors.onSurface,
                                        height: 1.5,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                  ),
                  const SizedBox(height: 22),
                  AuthGradientButton(
                    onPressed: _selectedRole == null
                        ? null
                        : () => setState(() => _roleConfirmed = true),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text('Continue to sign up'),
                        SizedBox(width: 8),
                        Icon(Icons.arrow_forward_rounded, size: 18),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextButton.icon(
                    onPressed: _toggleForm,
                    style: TextButton.styleFrom(
                      foregroundColor: _accent,
                      minimumSize: const Size(0, 44),
                    ),
                    icon: const Icon(Icons.arrow_back_rounded, size: 18),
                    label: const Text(
                      'Back to sign in',
                      style: TextStyle(
                        fontFamily: 'Roboto',
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Gradient icon tile used at the top of the auth cards.
  Widget _headerIcon(IconData icon, {double size = 52}) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(size * .3),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF1F4E7A), Color(0xFF137A72)],
      ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x26137A72),
          blurRadius: 12,
          offset: Offset(0, 3),
        ),
      ],
    ),
    child: Icon(icon, color: Colors.white, size: size * .5),
  );

  Widget _roleCards({bool compact = false}) {
    return FormField<String>(
      initialValue: _selectedRole,
      validator: (value) => value == 'renter' || value == 'owner'
          ? null
          : 'Choose a role to continue.',
      builder: (field) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Choose your account type',
            style: TextStyle(
              fontFamily: 'Roboto',
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          SizedBox(height: compact ? 8 : 10),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _roleChoiceCard(
                    field,
                    'renter',
                    Icons.search_rounded,
                    'Renter',
                    'Find and save homes',
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _roleChoiceCard(
                    field,
                    'owner',
                    Icons.home_work_outlined,
                    'Owner',
                    'Manage listings',
                  ),
                ),
              ],
            ),
          ),
          if (field.errorText != null) ...[
            const SizedBox(height: 5),
            Text(
              field.errorText!,
              style: const TextStyle(
                fontFamily: 'Roboto',
                color: _errorRed,
                fontSize: 12,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _roleChoiceCard(
    FormFieldState<String> field,
    String role,
    IconData icon,
    String title,
    String description,
  ) {
    final selected = field.value == role;
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      button: true,
      selected: selected,
      label: '$title. $description',
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          field.didChange(role);
          setState(() => _selectedRole = role);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
          decoration: BoxDecoration(
            color: selected
                ? _accent.withValues(alpha: dark ? .12 : .07)
                : colors.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? _accent : colors.outlineVariant,
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      gradient: selected
                          ? const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFF1F4E7A), Color(0xFF137A72)],
                            )
                          : null,
                      color: selected ? null : _accent.withValues(alpha: .12),
                    ),
                    child: Icon(
                      icon,
                      size: 21,
                      color: selected ? Colors.white : _accent,
                    ),
                  ),
                  const Spacer(),
                  Icon(
                    selected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: selected ? _accent : colors.outline,
                    size: 20,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                title,
                style: TextStyle(
                  fontFamily: 'Roboto',
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Roboto',
                  fontSize: 12.5,
                  height: 1.35,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget roleDropdown({bool compact = false}) {
    final colors = Theme.of(context).colorScheme;
    return DropdownButtonFormField<String>(
      initialValue: _selectedRole,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: 'Account type',
        prefixIcon: Icon(
          Icons.manage_accounts_outlined,
          color: _accent,
          size: 20,
        ),
        filled: true,
        fillColor: colors.surfaceContainerHighest,
        isDense: true,
        contentPadding: EdgeInsets.symmetric(
          horizontal: 14,
          vertical: compact ? 13 : 16,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: BmColors.border, width: 1.1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: _accent, width: 1.6),
        ),
      ),
      items: const [
        DropdownMenuItem<String>(
          value: 'renter',
          child: Text('Renter — find a boarding house'),
        ),
        DropdownMenuItem<String>(
          value: 'owner',
          child: Text('Owner — manage a boarding house'),
        ),
      ],
      onChanged: (value) {
        if (value == null) return;
        setState(() => _selectedRole = value);
      },
      validator: (value) => value == 'renter' || value == 'owner'
          ? null
          : 'Choose an account type.',
    );
  }

  Widget _inputField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    required String? Function(String?) validator,
    bool obscure = false,
    Widget? suffix,
    bool requiredField = false,
    bool showLiveValidation = false,
    bool compact = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return TextFormField(
      controller: controller,
      obscureText: obscure,
      validator: validator,
      autovalidateMode: showLiveValidation
          ? AutovalidateMode.onUserInteraction
          : AutovalidateMode.disabled,
      style: TextStyle(
        fontFamily: 'Roboto',
        fontSize: 14,
        color: colors.onSurface,
        fontWeight: FontWeight.w500,
      ),
      decoration: InputDecoration(
        label: Text.rich(
          TextSpan(
            children: [
              TextSpan(text: label),
              if (requiredField)
                const TextSpan(
                  text: ' *',
                  style: TextStyle(
                    color: _errorRed,
                    fontWeight: FontWeight.w800,
                  ),
                ),
            ],
          ),
        ),
        labelStyle: TextStyle(
          fontFamily: 'Roboto',
          color: colors.onSurfaceVariant,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        floatingLabelStyle: TextStyle(
          fontFamily: 'Roboto',
          color: _accent,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
        prefixIcon: Icon(icon, color: _accent, size: 20),
        suffixIcon: suffix,
        filled: true,
        fillColor: dark ? const Color(0xFF1A2639) : const Color(0xFFF7F9FC),
        isDense: true,
        contentPadding: EdgeInsets.symmetric(
          horizontal: 14,
          vertical: compact ? 13 : 16,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(
            color: dark ? const Color(0xFF34445E) : BmColors.border,
            width: 1.1,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: _accent, width: 1.8),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: _errorRed, width: 1.1),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: _errorRed, width: 1.5),
        ),
        errorStyle: TextStyle(fontFamily: 'Roboto', fontSize: 12, height: 1.3),
      ),
    );
  }

  void _showForgotPassword() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        icon: Icon(Icons.lock_reset_rounded, color: _accent, size: 42),
        title: Text(
          'Forgot password?',
          style: TextStyle(fontFamily: 'Roboto', fontWeight: FontWeight.w700),
        ),
        content: Text(
          'Password recovery needs to be connected to your authentication '
          'service before it can send a reset link.',
          style: TextStyle(
            fontFamily: 'Roboto',
            fontSize: 13,
            height: 1.6,
            color: Theme.of(dialogContext).colorScheme.onSurfaceVariant,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(
              'Close',
              style: TextStyle(
                fontFamily: 'Roboto',
                color: _accent,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context),
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: Stack(
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final bool compact = constraints.maxWidth < 850;

                if (compact) {
                  return SafeArea(
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          SizedBox(
                            height: constraints.maxHeight < 700 ? 350 : 430,
                            child: _buildPromoPanel(compact: true),
                          ),
                          _buildFormPanel(compact: true),
                        ],
                      ),
                    ),
                  );
                }

                return Row(
                  children: [
                    Expanded(flex: 53, child: _buildPromoPanel()),
                    Expanded(flex: 47, child: _buildFormPanel()),
                  ],
                );
              },
            ),
            Positioned(
              top: 8,
              right: 8,
              child: SafeArea(
                child: Material(
                  color: Theme.of(context).colorScheme.surface
                      .withValues(alpha: .9),
                  shape: const CircleBorder(),
                  child: const BoardMapThemeToggle(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
