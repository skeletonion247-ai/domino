import 'package:flutter/material.dart';

import '../l10n/translations.dart';
import '../services/account_service.dart';
import '../services/player_profile.dart';
import '../theme/arcade_ui.dart';
import 'level_avatar.dart';

/// Opens the shared account sheet (login / register / current account).
Future<void> showAuthDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierColor: ArcadeColors.navyDeep.withValues(alpha: 0.55),
    builder: (_) => const AuthDialog(),
  );
}

class AuthDialog extends StatefulWidget {
  const AuthDialog({super.key});

  @override
  State<AuthDialog> createState() => _AuthDialogState();
}

class _AuthDialogState extends State<AuthDialog> {
  final _user = TextEditingController();
  final _pass = TextEditingController();
  final _confirm = TextEditingController();

  bool _register = false;
  bool _busy = false;
  bool _showPassword = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _user.text = AccountService.instance.username ?? '';
    AccountService.instance.addListener(_onAccount);
  }

  @override
  void dispose() {
    AccountService.instance.removeListener(_onAccount);
    _user.dispose();
    _pass.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _onAccount() {
    if (mounted) setState(() {});
  }

  bool get _loggedIn => AccountService.instance.username != null;

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final user = _user.text.trim();
    final pass = _pass.text;

    if (user.length < 3) {
      setState(() => _error = tr('Username must be at least 3 characters'));
      return;
    }
    if (pass.length < 4) {
      setState(() => _error = tr('Password must be at least 4 characters'));
      return;
    }
    if (_register && _confirm.text != pass) {
      setState(() => _error = tr('Passwords do not match'));
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    final account = AccountService.instance;
    if (_register) {
      await account.register(user, pass);
    } else {
      await account.login(user, pass);
    }

    // The socket replies asynchronously; wait for either auth or an error.
    final deadline = DateTime.now().add(const Duration(seconds: 12));
    while (mounted && account.username == null && account.error == null) {
      if (DateTime.now().isAfter(deadline)) break;
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    if (!mounted) return;

    if (account.username != null) {
      final messenger = ScaffoldMessenger.of(context);
      setState(() => _busy = false);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(content: Text('${tr('Logged in as')} ${account.username}')),
      );
    } else {
      setState(() {
        _busy = false;
        _error = account.error ?? tr('Could not reach the server.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
      child: Container(
        width: 380,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.white, Color(0xFFEAF3FC)],
          ),
          boxShadow: [
            BoxShadow(
              color: ArcadeColors.navyDeep.withValues(alpha: 0.35),
              blurRadius: 28,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _header(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
              child: _loggedIn ? _accountView() : _formView(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF173F7A), ArcadeColors.navyDeep],
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
            ),
            child: const Icon(
              Icons.person_rounded,
              color: Colors.white,
              size: 23,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('ACCOUNT'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.4,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  tr('Save your progress and play online'),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.68),
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: Icon(
              Icons.close_rounded,
              color: Colors.white.withValues(alpha: 0.8),
            ),
          ),
        ],
      ),
    );
  }

  Widget _formView() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _toggle(),
        const SizedBox(height: 16),
        _field(
          controller: _user,
          hint: tr('Username'),
          icon: Icons.person_outline_rounded,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: 10),
        _field(
          controller: _pass,
          hint: tr('Password'),
          icon: Icons.lock_outline_rounded,
          obscure: !_showPassword,
          textInputAction: _register
              ? TextInputAction.next
              : TextInputAction.done,
          onSubmitted: _register ? null : (_) => _submit(),
          suffix: IconButton(
            onPressed: () => setState(() => _showPassword = !_showPassword),
            icon: Icon(
              _showPassword
                  ? Icons.visibility_off_rounded
                  : Icons.visibility_rounded,
              size: 19,
              color: ArcadeColors.navy.withValues(alpha: 0.45),
            ),
          ),
        ),
        if (_register) ...[
          const SizedBox(height: 10),
          _field(
            controller: _confirm,
            hint: tr('Confirm password'),
            icon: Icons.lock_reset_rounded,
            obscure: !_showPassword,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFEDED),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFFFC9C9)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  size: 17,
                  color: Color(0xFFC62828),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      color: Color(0xFFB71C1C),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        _primaryButton(
          label: _register ? tr('CREATE ACCOUNT') : tr('LOGIN'),
          colors: _register
              ? const [ArcadeColors.gold, ArcadeColors.goldDeep]
              : const [ArcadeColors.green, ArcadeColors.greenDeep],
          textColor: _register ? ArcadeColors.navy : Colors.white,
          onTap: _busy ? null : _submit,
        ),
      ],
    );
  }

  Widget _toggle() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: ArcadeColors.navy.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          _toggleItem(tr('LOGIN'), !_register, () {
            setState(() {
              _register = false;
              _error = null;
            });
          }),
          _toggleItem(tr('REGISTER'), _register, () {
            setState(() {
              _register = true;
              _error = null;
            });
          }),
        ],
      ),
    );
  }

  Widget _toggleItem(String label, bool selected, VoidCallback onTap) {
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _busy ? null : onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? ArcadeColors.navy : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: ArcadeColors.navy.withValues(alpha: 0.28),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected
                  ? Colors.white
                  : ArcadeColors.navy.withValues(alpha: 0.55),
              fontSize: 10.5,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.9,
            ),
          ),
        ),
      ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    bool obscure = false,
    TextInputAction? textInputAction,
    ValueChanged<String>? onSubmitted,
    Widget? suffix,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      enabled: !_busy,
      autocorrect: false,
      enableSuggestions: false,
      textInputAction: textInputAction,
      onSubmitted: onSubmitted,
      style: const TextStyle(
        color: ArcadeColors.navy,
        fontSize: 13,
        fontWeight: FontWeight.w700,
      ),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(
          color: ArcadeColors.navy.withValues(alpha: 0.38),
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        prefixIcon: Icon(
          icon,
          size: 19,
          color: ArcadeColors.navy.withValues(alpha: 0.4),
        ),
        suffixIcon: suffix,
        filled: true,
        fillColor: const Color(0xFFF2F6FB),
        contentPadding: const EdgeInsets.symmetric(vertical: 15),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(
            color: ArcadeColors.navy.withValues(alpha: 0.08),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: ArcadeColors.skyDeep, width: 1.5),
        ),
      ),
    );
  }

  Widget _primaryButton({
    required String label,
    required List<Color> colors,
    required VoidCallback? onTap,
    Color textColor = Colors.white,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 150),
        opacity: onTap == null ? 0.65 : 1,
        child: Container(
          height: 50,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: colors,
            ),
            borderRadius: BorderRadius.circular(15),
            boxShadow: [
              BoxShadow(
                color: colors.last.withValues(alpha: 0.4),
                blurRadius: 12,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: _busy
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    valueColor: AlwaysStoppedAnimation(Colors.white),
                  ),
                )
              : Text(
                  label,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.3,
                  ),
                ),
        ),
      ),
    );
  }

  Widget _accountView() {
    final account = AccountService.instance;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LevelAvatar(
          name: account.username ?? 'You',
          team: 0,
          level: PlayerProfile.instance.level,
          size: 64,
        ),
        const SizedBox(height: 10),
        Text(
          account.username ?? '',
          style: const TextStyle(
            color: ArcadeColors.navy,
            fontSize: 16,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _statChip(
              Icons.monetization_on_rounded,
              '${account.coins}',
              const Color(0xFFF2A100),
            ),
            const SizedBox(width: 8),
            _statChip(
              Icons.diamond_rounded,
              '${account.gems}',
              const Color(0xFF7C4DFF),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _primaryButton(
          label: tr('LOGOUT'),
          colors: const [ArcadeColors.skyTop, ArcadeColors.skyDeep],
          onTap: () {
            AccountService.instance.logout();
            Navigator.of(context).pop();
          },
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            tr('CLOSE'),
            style: TextStyle(
              color: ArcadeColors.navy.withValues(alpha: 0.6),
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
            ),
          ),
        ),
      ],
    );
  }

  Widget _statChip(IconData icon, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 5),
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}
