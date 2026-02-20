import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:provider/provider.dart';
import 'dart:io' show Platform;
import 'package:purchases_flutter/purchases_flutter.dart';

import '../controllers/subscription_controller.dart';
import '../providers/transaction_provider.dart';
import '../providers/subscription_provider.dart';
import '../services/iap_service.dart';

class SubscriptionDialog extends StatefulWidget {
  final String currentPlanId;
  final String? businessId;
  final Function(String) onPlanSelected;

  const SubscriptionDialog({
    super.key,
    required this.currentPlanId,
    this.businessId,
    required this.onPlanSelected,
  });

  @override
  State<SubscriptionDialog> createState() => _SubscriptionDialogState();
}

class _SubscriptionDialogState extends State<SubscriptionDialog> {
  bool _isLoading = false;
  Offerings? _offerings;
  String? _errorMessage;

  bool get _isMobile => !kIsWeb && (Platform.isIOS || Platform.isAndroid);

  @override
  void initState() {
    super.initState();
    if (_isMobile) {
      _fetchOfferings();
    }
  }

  Future<void> _fetchOfferings() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final offerings = await IAPService().fetchOfferings();
      if (offerings == null || offerings.current == null) {
        _errorMessage = "No offerings found. Please check configuration.";
      } else {
        _offerings = offerings;
      }
    } catch (e) {
      _errorMessage = "Error fetching subscription options: $e";
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _purchasePackage(Package package) async {
    setState(() => _isLoading = true);
    try {
      dynamic result = await IAPService().purchasePackage(package);

      if (mounted) {
        if (result != null) {
          // Success
          Navigator.pop(context);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text("Subscription successful! Updating..."),
            ),
          );
          // Provider listener handles the rest
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text("Purchase failed: $e")));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _restorePurchases() async {
    setState(() => _isLoading = true);
    try {
      await IAPService().restorePurchases();
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text("Purchases restored.")));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text("Restore failed: $e")));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        padding: const EdgeInsets.all(20),
        constraints: const BoxConstraints(maxWidth: 400, maxHeight: 600),
        child: Column(
          children: [
            Text(
              "Choose Your Plan",
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: _isMobile ? _buildMobileContent() : _buildWebContent(),
            ),
            const SizedBox(height: 16),
            if (_isMobile)
              TextButton(
                onPressed: _restorePurchases,
                child: const Text("Restore Purchases"),
              ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Close"),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileContent() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final bool hasOfferings =
        _offerings != null &&
        _offerings!.current != null &&
        _offerings!.current!.availablePackages.isNotEmpty;

    if (hasOfferings) {
      final packages = _offerings!.current!.availablePackages;
      return ListView.builder(
        itemCount: packages.length,
        itemBuilder: (context, index) {
          final package = packages[index];
          final product = package.storeProduct;

          return Card(
            margin: const EdgeInsets.only(bottom: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            child: ListTile(
              title: Text(
                product.title,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(product.description),
              trailing: Text(
                product.priceString,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              onTap: () => _purchasePackage(package),
            ),
          );
        },
      );
    }

    // Fallback: Show static UI so Apple Review can see the intended implementation
    // even if the Store connection or configuration is incomplete.
    return ListView(
      children: [
        if (_errorMessage != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8.0),
            child: Text(
              "Store unavailable: $_errorMessage",
              style: const TextStyle(color: Colors.red, fontSize: 12),
              textAlign: TextAlign.center,
            ),
          ),
        ...SubscriptionController.plans.entries.map((entry) {
          final id = entry.key;
          final plan = entry.value;

          // Skip free/custom in IAP list usually, but show them for completeness/fallback
          if (id == 'free' || id == 'custom') {
            if (id == 'free' && widget.currentPlanId == 'free') {
              return const SizedBox.shrink();
            }
            if (id == 'custom') return const SizedBox.shrink();
          }

          final isCurrent = id == widget.currentPlanId;

          return Card(
            margin: const EdgeInsets.only(bottom: 12),
            shape: RoundedRectangleBorder(
              side:
                  isCurrent
                      ? const BorderSide(color: Colors.blue, width: 2)
                      : BorderSide.none,
              borderRadius: BorderRadius.circular(12),
            ),
            child: ListTile(
              title: Text(
                plan['name'],
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                "${plan['maxAdmins']} Admins • ${plan['maxEmployees']} Employees",
              ),
              trailing: Text(
                id == 'free' ? "Free" : "\$${plan['price']}",
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              onTap: () {
                if (isCurrent) return;

                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      "Connecting to Store... (Check Configuration)",
                    ),
                    duration: Duration(seconds: 2),
                  ),
                );
                // Retry fetching to see if it works now
                _fetchOfferings();
              },
            ),
          );
        }),
      ],
    );
  }

  Widget _buildWebContent() {
    return ListView(
      children:
          SubscriptionController.plans.entries.map((entry) {
            final id = entry.key;
            final plan = entry.value;
            final isCurrent = id == widget.currentPlanId;

            return Card(
              color: isCurrent ? Colors.blue.shade50 : null,
              margin: const EdgeInsets.only(bottom: 12),
              shape: RoundedRectangleBorder(
                side:
                    isCurrent
                        ? const BorderSide(color: Colors.blue, width: 2)
                        : BorderSide.none,
                borderRadius: BorderRadius.circular(12),
              ),
              child: ListTile(
                title: Text(
                  plan['name'],
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle:
                    id == 'custom'
                        ? const Text("Contact us for tailored solutions")
                        : Text(
                          "${plan['maxAdmins']} Admins • ${plan['maxEmployees']} Employees",
                        ),
                trailing:
                    isCurrent
                        ? const Icon(Icons.check_circle, color: Colors.blue)
                        : Text(
                          id == 'free' ? "Free" : "\$${plan['price']}",
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                onTap:
                    isCurrent
                        ? null
                        : () async {
                          if (id == 'custom') {
                            Navigator.pop(context);
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  "Please email us at support@example.com",
                                ),
                              ),
                            );
                            return;
                          }

                          // FREE PLAN
                          if (id == 'free') {
                            widget.onPlanSelected(id);
                            Navigator.pop(context);
                            return;
                          }

                          // PAID PLAN
                          if (widget.businessId == null) return;

                          try {
                            final transactionProvider =
                                Provider.of<TransactionProvider>(
                                  context,
                                  listen: false,
                                );
                            final subscriptionProvider =
                                Provider.of<SubscriptionProvider>(
                                  context,
                                  listen: false,
                                );

                            // 1. Provisional access
                            subscriptionProvider.setProvisionalUpgrade(id);

                            // 2. Create transaction (pending)
                            final transactionId = await transactionProvider
                                .createTransaction(
                                  businessId: widget.businessId!,
                                  planId: id,
                                  amount:
                                      double.tryParse(
                                        plan['price'].toString(),
                                      ) ??
                                      0.0,
                                );

                            // 3. Start checkout (redirect / external payment)
                            await SubscriptionController().startCheckout(
                              planId: id,
                              businessId: widget.businessId!,
                              transactionId: transactionId,
                            );

                            // 4. Show verifying dialog
                            if (!context.mounted) return;

                            showDialog(
                              context: context,
                              barrierDismissible: false,
                              builder:
                                  (ctx) => AlertDialog(
                                    title: const Text("Verifying Payment"),
                                    content: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: const [
                                        CircularProgressIndicator(),
                                        SizedBox(height: 16),
                                        Text(
                                          "We are confirming your payment.\nThis may take a moment after payment is successful.",
                                          textAlign: TextAlign.center,
                                        ),
                                      ],
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () async {
                                          // 1. Cancel transaction
                                          await transactionProvider
                                              .cancelTransaction(transactionId);

                                          // 2. Clear local UI state
                                          subscriptionProvider
                                              .clearProvisionalUpgrade();

                                          // 3. Close dialog
                                          if (context.mounted) {
                                            Navigator.pop(context);
                                            ScaffoldMessenger.of(
                                              context,
                                            ).showSnackBar(
                                              const SnackBar(
                                                content: Text(
                                                  "Payment verification cancelled.",
                                                ),
                                              ),
                                            );
                                          }
                                        },
                                        child: const Text("Cancel"),
                                      ),
                                    ],
                                  ),
                            );

                            // 5. Wait for backend confirmation
                            transactionProvider.waitForCompletion(transactionId).then((
                              success,
                            ) {
                              if (!context.mounted) return;

                              if (success) {
                                showDialog(
                                  context: context,
                                  barrierDismissible: false,
                                  builder:
                                      (_) => AlertDialog(
                                        title: const Text("Payment Confirmed"),
                                        content: Text(
                                          "Your subscription has been successfully upgraded to ${plan['name']}.",
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed:
                                                () => {
                                                  Navigator.pop(context),
                                                  Navigator.pop(context),
                                                  Navigator.pop(context),
                                                },

                                            child: const Text("Continue"),
                                          ),
                                        ],
                                      ),
                                );
                              } else {
                                subscriptionProvider.clearProvisionalUpgrade();

                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      "Payment not confirmed yet. Please check your email or try again.",
                                    ),
                                  ),
                                );
                              }
                            });
                          } catch (e) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text("Error: $e")),
                            );
                          }
                        },
              ),
            );
          }).toList(),
    );
  }
}
