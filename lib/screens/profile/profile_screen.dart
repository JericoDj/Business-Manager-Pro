import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:file_picker/file_picker.dart';

import '../../providers/auth_provider.dart';
import '../../providers/subscription_provider.dart';

import '../../utils/my_colors.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  int hoveredIndex = -1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final auth = context.read<AuthProvider>();
      final profile = auth.currentUserProfile;
      if (profile != null && profile['businessId'] != null) {
        context.read<SubscriptionProvider>().loadSubscription(
          profile['businessId'],
        );
      }
    });
  }

  Future<void> _pickImage(AuthProvider auth) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
    );

    if (result == null || !mounted) return;

    final bytes = result.files.first.bytes;
    final name = result.files.first.name;

    if (bytes == null) return;

    final error = await auth.uploadProfileImage(bytes: bytes, fileName: name);

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          error == null ? "Profile image updated" : "Upload failed: $error",
        ),
      ),
    );
  }

  Future<void> _showEditProfileDialog(
    BuildContext context,
    Map<String, dynamic> user,
    AuthProvider auth,
  ) async {
    final nameController = TextEditingController(text: user['name']);
    final phoneController = TextEditingController(text: user['phone']);
    bool isLoading = false;

    await showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              backgroundColor: Colors.white,
              title: Text(
                "Edit Profile",
                style: GoogleFonts.outfit(fontWeight: FontWeight.bold),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameController,
                    decoration: const InputDecoration(
                      labelText: "Name",
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: phoneController,
                    decoration: const InputDecoration(
                      labelText: "Phone",
                      border: OutlineInputBorder(),
                    ),
                    keyboardType: TextInputType.phone,
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text("Cancel"),
                ),
                ElevatedButton(
                  onPressed:
                      isLoading
                          ? null
                          : () async {
                            setState(() => isLoading = true);
                            final error = await auth.updateUserProfile(
                              name: nameController.text.trim(),
                              phone: phoneController.text.trim(),
                            );
                            if (!context.mounted) return;
                            setState(() => isLoading = false);

                            if (error == null) {
                              Navigator.pop(context);
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text("Profile updated successfully"),
                                ),
                              );
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(error),
                                  backgroundColor: Colors.red,
                                ),
                              );
                            }
                          },
                  child:
                      isLoading
                          ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                          : const Text("Save"),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showJoinOrganizationDialog(
    BuildContext context,
    AuthProvider auth,
  ) async {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: Colors.white,
          title: Text(
            "Join Organization",
            style: GoogleFonts.outfit(fontWeight: FontWeight.bold),
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: auth.findPendingInvitations(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const SizedBox(
                    height: 100,
                    child: Center(child: CircularProgressIndicator()),
                  );
                }

                if (snapshot.hasError) {
                  return Text("Error: ${snapshot.error}");
                }

                final invitations = snapshot.data ?? [];

                if (invitations.isEmpty) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.mark_email_read_outlined,
                        size: 48,
                        color: Colors.grey,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        "No pending invitations found for your email.",
                        textAlign: TextAlign.center,
                        style: GoogleFonts.roboto(color: Colors.grey),
                      ),
                    ],
                  );
                }

                return ListView.separated(
                  shrinkWrap: true,
                  itemCount: invitations.length,
                  separatorBuilder: (_, __) => const Divider(),
                  itemBuilder: (context, index) {
                    final invite = invitations[index];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        invite['companyName'] ?? "Unknown Business",
                        style: GoogleFonts.roboto(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text("Role: ${invite['role']}"),
                      trailing: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: MyColors.accent,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () async {
                          // Join logic
                          Navigator.pop(
                            context,
                          ); // Close dialog first? Or show loading?

                          // Show loading snackbar or keep dialog open?
                          // Let's close and show snackbar for simplicity

                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text("Joining...")),
                          );

                          final error = await auth.joinOrganization(
                            pendingUserDocId: invite['id'],
                            businessId: invite['businessId'],
                            role: invite['role'],
                            companyName: invite['companyName'],
                          );

                          if (!context.mounted) return;

                          if (error == null) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  "Successfully joined! Switching...",
                                ),
                              ),
                            );
                            // It should auto-switch due to logic in provider
                          } else {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text("Failed to join: $error"),
                                backgroundColor: Colors.red,
                              ),
                            );
                          }
                        },
                        child: const Text("Join"),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Close"),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    // final sub = context.watch<SubscriptionProvider>(); // No longer used

    final user = auth.currentUserProfile;
    if (user == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final width = MediaQuery.of(context).size.width;
    final contentWidth = width * (kIsWeb ? 0.45 : 0.90);

    return Scaffold(
      backgroundColor: MyColors.softWhite,

      // ---------------- APP BAR ----------------
      appBar: AppBar(
        backgroundColor: MyColors.darkShade,
        foregroundColor: Colors.white,
        centerTitle: true,
        title: Text(
          "Profile",
          style: GoogleFonts.roboto(fontWeight: FontWeight.bold),
        ),
      ),

      // ---------------- BODY ----------------
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: SizedBox(
            width: contentWidth,
            child: Column(
              children: [
                _header(user, auth),
                const SizedBox(height: 24),
                _businessCard(user),
                const SizedBox(height: 24),
                _sectionHeader("Account Settings"),
                _settingsTile(
                  icon: Icons.group_add_outlined,
                  title: "Join Organization",
                  onTap: () => _showJoinOrganizationDialog(context, auth),
                ),
                _settingsTile(
                  icon: Icons.person_outline,
                  title: "Edit Profile",
                  onTap: () => _showEditProfileDialog(context, user, auth),
                ),
                _settingsTile(
                  icon: Icons.lock_outline,
                  title: "Change Password",
                  onTap: () => context.push('/change-password'),
                ),
                // Notifications removed
                const SizedBox(height: 24),
                _sectionHeader("Support"),
                _settingsTile(
                  icon: Icons.help_outline,
                  title: "Help & Support",
                  onTap: () => context.push('/help-support'),
                ),
                _settingsTile(
                  icon: Icons.privacy_tip_outlined,
                  title: "Privacy Policy",
                  onTap: () {
                    context.push("/privacy-policy");
                  },
                ),
                const SizedBox(height: 32),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () async {
                      await auth.logout();
                      if (context.mounted) {
                        context.go('/login');
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red.shade50,
                      foregroundColor: Colors.red,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      "Log Out",
                      style: GoogleFonts.outfit(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Center(
                  child: TextButton(
                    onPressed: () => _showDeleteAccountDialog(context, auth),
                    child: Text(
                      "Delete Account",
                      style: GoogleFonts.outfit(color: Colors.grey),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(Map<String, dynamic> user, AuthProvider auth) {
    return Column(
      children: [
        Stack(
          children: [
            Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 4),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.1),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: CircleAvatar(
                radius: 50,
                backgroundColor: MyColors.lightShade,
                backgroundImage:
                    user['photoURL'] != null
                        ? NetworkImage(user['photoURL'])
                        : null,
                child:
                    user['photoURL'] == null
                        ? Text(
                          (user['name'] ?? "U")[0].toUpperCase(),
                          style: GoogleFonts.outfit(
                            fontSize: 32,
                            fontWeight: FontWeight.bold,
                            color: MyColors.primary,
                          ),
                        )
                        : null,
              ),
            ),
            Positioned(
              bottom: 0,
              right: 0,
              child: GestureDetector(
                onTap: () => _pickImage(auth),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: MyColors.primary,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.camera_alt,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          user['name'] ?? "User",
          style: GoogleFonts.outfit(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: MyColors.darkShade,
          ),
        ),
        Text(
          user['email'] ?? "",
          style: GoogleFonts.outfit(fontSize: 16, color: Colors.grey),
        ),
      ],
    );
  }

  // ------------------------------------------------------------
  // BUSINESS + SUBSCRIPTION CARD
  // ------------------------------------------------------------
  Widget _businessCard(Map<String, dynamic>? user) {
    if (user == null) return const SizedBox.shrink();

    final List organizations = (user['organizations'] as List?) ?? [];
    final currentBusinessId = user['businessId'];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      margin: const EdgeInsets.only(bottom: 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            offset: const Offset(0, 4),
            blurRadius: 16,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                "My Organizations",
                style: GoogleFonts.outfit(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: MyColors.darkShade,
                ),
              ),
              IconButton(
                onPressed: () {
                  context.push('/create-organization');
                },
                icon: const Icon(Icons.add_circle, color: MyColors.primary),
                tooltip: "Create Organization",
              ),
            ],
          ),
          const SizedBox(height: 16),

          if (organizations.isEmpty)
            const Text("No organizations found. Create or join one."),

          ...organizations.map((org) {
            final isSelected = org['id'] == currentBusinessId;
            return ListTile(
              leading: Icon(
                Icons.business,
                color: isSelected ? MyColors.primary : Colors.grey,
              ),
              title: Text(
                org['name'] ?? "Unknown",
                style: GoogleFonts.outfit(fontWeight: FontWeight.w500),
              ),
              subtitle: Text(org['role'] ?? "Member"),
              trailing:
                  isSelected
                      ? const Icon(Icons.check_circle, color: Colors.green)
                      : ElevatedButton(
                        onPressed: () async {
                          final auth = Provider.of<AuthProvider>(
                            context,
                            listen: false,
                          );
                          await auth.switchOrganization(org['id']);
                        },
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          minimumSize: Size.zero,
                        ),
                        child: const Text("Switch"),
                      ),
            );
          }),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        title,
        style: GoogleFonts.outfit(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: MyColors.darkShade,
        ),
      ),
    );
  }

  Widget _settingsTile({
    required IconData icon,
    required String title,
    required VoidCallback onTap,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 0),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: ListTile(
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: MyColors.primary.withOpacity(0.05),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, color: MyColors.primary, size: 20),
        ),
        title: Text(
          title,
          style: GoogleFonts.outfit(
            fontSize: 16,
            fontWeight: FontWeight.w500,
            color: MyColors.darkShade,
          ),
        ),
        trailing: const Icon(
          Icons.arrow_forward_ios,
          size: 16,
          color: Colors.grey,
        ),
        onTap: onTap,
      ),
    );
  }

  void _showDeleteAccountDialog(BuildContext context, AuthProvider auth) {
    final passwordController = TextEditingController();

    // ... implementation logic ...
    showDialog(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text("Delete Account"),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  "This action is irreversible. All your data will be permanently deleted.",
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: passwordController,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: "Confirm Password",
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => context.pop(),
                child: const Text("Cancel"),
              ),
              TextButton(
                onPressed: () async {
                  if (passwordController.text.isEmpty) return;
                  final err = await auth.deleteAccount(passwordController.text);
                  if (context.mounted) {
                    if (err != null) {
                      ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(SnackBar(content: Text(err)));
                    } else {
                      context.go('/login');
                    }
                  }
                },
                style: TextButton.styleFrom(foregroundColor: Colors.red),
                child: const Text("Delete Permanently"),
              ),
            ],
          ),
    );
  }
}
