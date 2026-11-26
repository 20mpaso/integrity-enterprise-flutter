part of 'main.dart';

class AccountGate extends StatefulWidget {
  final CloudSession session;
  final Widget Function(CloudSession) workspace;
  const AccountGate({
    super.key,
    required this.session,
    required this.workspace,
  });
  @override
  State<AccountGate> createState() => _AccountGateState();
}

class _AccountGateState extends State<AccountGate> {
  @override
  void initState() {
    super.initState();
    widget.session.start();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.session,
    builder: (context, _) {
      final s = widget.session;
      if (s.loading)
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      if (s.info == null) return LoginPage(session: s);
      if (s.mustChange) return PasswordPage(session: s, requiredChange: true);
      if (s.membership == null)
        return Scaffold(
          appBar: AppBar(title: const Text('Choose your business')),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              for (final m in s.memberships)
                Card(
                  child: ListTile(
                    title: Text(m['business_name']),
                    subtitle: Text(roleLabel(m['role'])),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => s.selectBusiness(m['business_id']),
                  ),
                ),
              TextButton(onPressed: s.logout, child: const Text('Sign out')),
            ],
          ),
        );
      if (!s.ready)
        return Scaffold(
          appBar: AppBar(title: const Text('Reconnect to verify access')),
          body: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text(
                  'Your offline access period has ended. Connect to verify your account. Pending changes remain saved.',
                ),
                FilledButton(
                  onPressed: s.refresh,
                  child: const Text('Reconnect'),
                ),
                TextButton(onPressed: s.logout, child: const Text('Sign out')),
              ],
            ),
          ),
        );
      return widget.workspace(s);
    },
  );
}

String roleLabel(String? role) => switch (role) {
  'owner' => 'Administrator',
  'accountant' => 'Accountant',
  'sales_agent' => 'Sales Agent',
  _ => 'Member',
};

class LoginPage extends StatefulWidget {
  final CloudSession session;
  const LoginPage({super.key, required this.session});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final username = TextEditingController(), password = TextEditingController();
  bool hidden = true;
  @override
  void dispose() {
    username.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (username.text.trim().isEmpty || password.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter your username and password.')),
      );
      return;
    }
    await widget.session.login(username.text, password.text);
    if (mounted) password.clear();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(28),
                  decoration: BoxDecoration(
                    color: green,
                    borderRadius: BorderRadius.circular(28),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Image.asset('assets/logo.png', height: 58),
                      ),
                      const SizedBox(height: 26),
                      const Text(
                        'Your business.\nTogether.',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 32,
                          height: 1.1,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'INTEGRITY ENTERPRISE',
                        style: TextStyle(
                          color: lime,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.8,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                const Text(
                  'Welcome back',
                  style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Sign in with the username assigned to you.',
                  style: TextStyle(color: muted),
                ),
                const SizedBox(height: 24),
                AutofillGroup(
                  child: Column(
                    children: [
                      TextField(
                        controller: username,
                        enabled: !widget.session.busy,
                        autofillHints: const [AutofillHints.username],
                        autocorrect: false,
                        textCapitalization: TextCapitalization.none,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Username',
                          prefixIcon: Icon(Icons.person_outline),
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: password,
                        enabled: !widget.session.busy,
                        obscureText: hidden,
                        enableSuggestions: false,
                        autocorrect: false,
                        autofillHints: const [AutofillHints.password],
                        onSubmitted: (_) => submit(),
                        decoration: InputDecoration(
                          labelText: 'Password',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            tooltip: hidden ? 'Show password' : 'Hide password',
                            onPressed: () => setState(() => hidden = !hidden),
                            icon: Icon(
                              hidden
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.session.error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      widget.session.error!,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: widget.session.busy ? null : submit,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: widget.session.busy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Sign in'),
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Forgot your password? Ask your administrator to reset it. Your first sign-in needs an internet connection.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted, fontSize: 12, height: 1.5),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class PasswordPage extends StatefulWidget {
  final CloudSession session;
  final bool requiredChange;
  const PasswordPage({
    super.key,
    required this.session,
    this.requiredChange = false,
  });
  @override
  State<PasswordPage> createState() => _PasswordPageState();
}

class _PasswordPageState extends State<PasswordPage> {
  final password = TextEditingController(), confirm = TextEditingController();
  bool busy = false;
  String? error;
  @override
  void dispose() {
    password.dispose();
    confirm.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (password.text.runes.length < 8 || password.text != confirm.text) {
      setState(
        () => error =
            'Use at least 8 characters and enter the same password twice.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.session.changePassword(password.text);
      if (mounted && !widget.requiredChange) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) {
        password.clear();
        confirm.clear();
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Set your password'),
      automaticallyImplyLeading: !widget.requiredChange,
    ),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Icon(Icons.lock_reset, size: 64, color: green),
        const SizedBox(height: 24),
        Text(
          widget.requiredChange
              ? 'Choose a private password before opening your business.'
              : 'Choose your new password. Other devices will need to sign in again.',
        ),
        const SizedBox(height: 24),
        TextField(
          controller: password,
          obscureText: true,
          enabled: !busy,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(
            labelText: 'New Password',
            helperText: 'At least 8 characters. Any combination is allowed.',
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: confirm,
          obscureText: true,
          enabled: !busy,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(labelText: 'Confirm Password'),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(error!, style: const TextStyle(color: Colors.red)),
          ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: busy ? null : save,
          child: Text(
            busy
                ? 'Saving…'
                : (widget.requiredChange ? 'Login' : 'Save password'),
          ),
        ),
        if (widget.requiredChange)
          TextButton(
            onPressed: busy ? null : widget.session.logout,
            child: const Text('Sign out'),
          ),
      ],
    ),
  );
}

class UsersPage extends StatefulWidget {
  final CloudSession session;
  const UsersPage({super.key, required this.session});
  @override
  State<UsersPage> createState() => _UsersPageState();
}

class _UsersPageState extends State<UsersPage> {
  List<Json> users = [];
  List<Json> locations = [];
  bool loading = true, more = false;
  int page = 0;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool next = false}) async {
    if (widget.session.role != 'owner') {
      setState(() {
        loading = false;
        error = 'Administrator access required.';
      });
      return;
    }
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final locationResult = await widget.session.api.call('list_locations', {
        'business_id': widget.session.businessId,
      });
      final r = await widget.session.api.call('list_users', {
        'business_id': widget.session.businessId,
        'page': next ? page + 1 : 0,
      });
      if (mounted)
        setState(() {
          locations = (locationResult['locations'] as List).cast<Json>();
          users = next
              ? [...users, ...(r['users'] as List).cast<Json>()]
              : (r['users'] as List).cast<Json>();
          page = next ? page + 1 : 0;
          more = r['has_more'] == true;
        });
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> edit([Json? user]) async {
    final profile = user?['profiles'] as Map?;
    final result = await Navigator.push<Json>(
      context,
      MaterialPageRoute(
        builder: (_) => EntryPage(
          title: user == null ? 'Create user' : 'Edit user',
          description: locations.isEmpty
              ? 'Add a location in More → Manage locations before saving this user.'
              : 'Users sign in with their username. Location sets the prefix for new agent receipts.',
          fields: [
            Field.text(
              'full_name',
              'Full name',
              value: profile?['full_name'] ?? '',
              required: true,
            ),
            Field.text(
              'username',
              'Username',
              value: profile?['username'] ?? '',
              required: true,
            ),
            if (user == null) Field.text('email', 'Email address (optional)'),
            Field.text('phone', 'Phone', value: profile?['phone'] ?? ''),
            Field.select('location_id', 'Location', {
              '': 'Select location',
              for (final location in locations)
                location['id']:
                    '${location['district_name']} (${location['abbreviation']})',
            }, user?['location_id'] ?? ''),
            if (user == null)
              Field.password(
                'password',
                'Temporary password · minimum 8 characters',
              ),
            Field.select('role', 'Role', {
              'accountant': 'Accountant',
              'sales_agent': 'Sales Agent',
            }, user?['role'] ?? 'sales_agent'),
            Field.select('active', 'Account status', {
              'true': 'Active',
              'false': 'Inactive',
            }, '${user?['is_active'] ?? true}'),
          ],
          save: (values) {
            if ((values['location_id'] ?? '').isEmpty) {
              throw const FormatException(
                'Select a location. Add one in Manage locations if the list is empty.',
              );
            }
            return widget.session.api.call(
              user == null ? 'create_user' : 'update_user',
              {
                'business_id': widget.session.businessId,
                'user_id': user?['user_id'],
                ...values,
                'is_active': values['active'] == 'true',
              },
            );
          },
        ),
      ),
    );
    if (result != null) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              user == null
                  ? 'User created. Share the temporary password privately.'
                  : 'User updated.',
            ),
          ),
        );
      await load();
    }
  }

  Future<void> deleteUser(Json user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete user?'),
        content: Text(
          'Delete ${user['profiles']['username']} permanently? Sync their devices first. Users with recorded activity cannot be deleted; deactivate them instead.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete user'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => loading = true);
    try {
      await widget.session.api.call('delete_user', {
        'business_id': widget.session.businessId,
        'user_id': user['user_id'],
      });
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('User deleted.')));
        await load();
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> reset(Json user) async {
    final result = await Navigator.push<Json>(
      context,
      MaterialPageRoute(
        builder: (_) => EntryPage(
          title: 'Reset password',
          description:
              'Set a temporary password for ${user['profiles']['username']}. Current sessions will be blocked. The user must choose their own password at the next login.',
          submit: 'Reset password',
          fields: [
            Field.password(
              'password',
              'Temporary password · minimum 8 characters',
            ),
            Field.password(
              'confirm',
              'Confirm temporary password',
              matches: 'password',
            ),
          ],
          save: (values) => widget.session.api.call('reset_password', {
            'business_id': widget.session.businessId,
            'user_id': user['user_id'],
            'password': values['password'],
          }),
        ),
      ),
    );
    if (result != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Password reset. Share the temporary password privately.',
          ),
        ),
      );
      await load();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Users & roles')),
    floatingActionButton: widget.session.role == 'owner'
        ? FloatingActionButton.extended(
            onPressed: loading ? null : () => edit(),
            icon: const Icon(Icons.person_add_outlined),
            label: const Text('Create user'),
          )
        : null,
    body: RefreshIndicator(
      onRefresh: () => load(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
        children: [
          const Text(
            'Your team',
            style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          const Text('Manage access to this business.'),
          const SizedBox(height: 16),
          if (loading) const LinearProgressIndicator(),
          if (error != null)
            Text(error!, style: const TextStyle(color: Colors.red)),
          for (final u in users)
            Card(
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: lime,
                  child: Icon(
                    u['role'] == 'owner'
                        ? Icons.admin_panel_settings_outlined
                        : Icons.person_outline,
                    color: green,
                  ),
                ),
                title: Text(
                  u['profiles']['full_name'] ??
                      u['profiles']['username'] ??
                      'User',
                ),
                subtitle: Text(
                  '${u['profiles']['username']} · ${roleLabel(u['role'])}\n${u['is_active'] == true ? 'Active' : 'Inactive'} · ${locations.where((l) => l['id'] == u['location_id']).map((l) => l['district_name']).firstOrNull ?? 'No location'}',
                ),
                isThreeLine: true,
                trailing:
                    !loading &&
                        ['accountant', 'sales_agent'].contains(u['role'])
                    ? PopupMenuButton<String>(
                        onSelected: (a) {
                          if (a == 'edit') edit(u);
                          if (a == 'reset') reset(u);
                          if (a == 'delete') deleteUser(u);
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'edit',
                            child: Text('Edit user'),
                          ),
                          PopupMenuItem(
                            value: 'reset',
                            child: Text('Reset password'),
                          ),
                          PopupMenuItem(
                            value: 'delete',
                            child: Text('Delete user'),
                          ),
                        ],
                      )
                    : null,
              ),
            ),
          if (more)
            TextButton(
              onPressed: loading ? null : () => load(next: true),
              child: const Text('Load more'),
            ),
        ],
      ),
    ),
  );
}
