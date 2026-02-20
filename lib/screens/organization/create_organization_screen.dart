import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../utils/my_colors.dart';

class CreateOrganizationScreen extends StatefulWidget {
  const CreateOrganizationScreen({super.key});

  @override
  State<CreateOrganizationScreen> createState() =>
      _CreateOrganizationScreenState();
}

class _CreateOrganizationScreenState extends State<CreateOrganizationScreen> {
  final companyNameController = TextEditingController();
  final companyCodeController = TextEditingController();
  final businessEmailController = TextEditingController();

  bool loading = false;

  @override
  Widget build(BuildContext context) {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final user = auth.currentUserProfile;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          "Create Organization",
          style: GoogleFonts.roboto(fontWeight: FontWeight.bold),
        ),
        backgroundColor: MyColors.darkShade,
        foregroundColor: Colors.white,
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                "Set up a new organization",
                style: GoogleFonts.roboto(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: MyColors.darkShade,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                "You will be the Super Admin of this organization.",
                style: GoogleFonts.roboto(color: Colors.grey),
              ),
              const SizedBox(height: 24),

              _inputField("Company Name", companyNameController),
              _inputField("Business Email", businessEmailController),
              _inputField("Company Code (Unique ID)", companyCodeController),

              const SizedBox(height: 32),

              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: MyColors.darkShade,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed:
                    loading
                        ? null
                        : () async {
                          if (companyNameController.text.isEmpty ||
                              companyCodeController.text.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text("Please fill required fields."),
                              ),
                            );
                            return;
                          }

                          setState(() => loading = true);

                          final error = await auth.createOrganization(
                            companyName: companyNameController.text.trim(),
                            businessEmail: businessEmailController.text.trim(),
                            companyCode: companyCodeController.text.trim(),
                            adminName: user?['name'] ?? "",
                            adminPhone: user?['phone'] ?? "",
                            adminAddress: user?['homeAddress'] ?? "",
                          );

                          if (!mounted) return;
                          setState(() => loading = false);

                          if (error != null) {
                            ScaffoldMessenger.of(
                              context,
                            ).showSnackBar(SnackBar(content: Text(error)));
                          } else {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text("Organization created!"),
                              ),
                            );
                            context.pop(); // Go back to profile
                          }
                        },
                child:
                    loading
                        ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                        : Text(
                          "Create Organization",
                          style: GoogleFonts.roboto(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _inputField(String label, TextEditingController controller) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextField(
        controller: controller,
        decoration: InputDecoration(
          labelText: label,
          labelStyle: GoogleFonts.roboto(),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 16,
          ),
        ),
      ),
    );
  }
}
