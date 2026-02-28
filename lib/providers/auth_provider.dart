import 'package:flutter/material.dart';
import 'package:get_storage/get_storage.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';

import '../repositories/authentication_repository.dart';

class AuthProvider extends ChangeNotifier {
  final AuthRepository _repo = AuthRepository();
  final GetStorage _storage = GetStorage();
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  User? currentUser;
  Map<String, dynamic>? currentUserProfile;
  bool initialized = false;

  bool isLoading = false;

  void setLoading(bool value) {
    isLoading = value;
    notifyListeners();
  }

  AuthProvider() {
    _initialize();
  }

  // FCM TOKEN METHODS
  Future<void> _saveFcmToken() async {
    final user = currentUser;
    if (user == null) return;
    try {
      String? token = await FirebaseMessaging.instance.getToken();

      // Fallback for iOS simulator which might not generate a new token
      if (token == null && currentUserProfile != null) {
        token = currentUserProfile!['fcmToken'] as String?;
      }

      if (token != null) {
        await _firestore.collection("users").doc(user.uid).update({
          "fcmToken": token,
        });
        if (currentUserProfile != null) {
          currentUserProfile!['fcmToken'] = token;
          _storage.write("profile", currentUserProfile);
        }
      }
    } catch (e) {
      print("Error saving FCM token: $e");
    }
  }

  Future<void> _removeFcmToken() async {
    final user = currentUser;
    if (user == null) return;
    try {
      await _firestore.collection("users").doc(user.uid).update({
        "fcmToken": FieldValue.delete(),
      });
    } catch (e) {
      print("Error removing FCM token: $e");
    }
  }

  // --- SANITIZER: Remove Timestamp and replace with ISO string ---
  Map<String, dynamic> _sanitizeForStorage(Map<String, dynamic> input) {
    final out = <String, dynamic>{};
    input.forEach((key, value) {
      if (value is Timestamp) {
        out[key] = value.toDate().toIso8601String();
      } else if (value is DateTime) {
        out[key] = value.toIso8601String();
      } else if (value is Map<String, dynamic>) {
        out[key] = _sanitizeForStorage(value);
      } else if (value is List) {
        out[key] =
            value.map((e) {
              if (e is Timestamp) return e.toDate().toIso8601String();
              if (e is DateTime) return e.toIso8601String();
              if (e is Map<String, dynamic>) return _sanitizeForStorage(e);
              return e;
            }).toList();
      } else {
        out[key] = value;
      }
    });
    return out;
  }

  // INITIALIZE PROVIDER
  void _initialize() async {
    String? savedUid = _storage.read("uid");

    if (savedUid != null) {
      currentUser = FirebaseAuth.instance.currentUser;

      if (currentUser != null) {
        await loadUserProfile(currentUser!.uid);
      }
    }

    // WATCH AUTH CHANGES
    _repo.authStateChanges.listen((user) async {
      currentUser = user;

      if (user == null) {
        _storage.erase();
        currentUserProfile = null;
      } else {
        _storage.write("uid", user.uid);
        await loadUserProfile(user.uid);
        if (currentUserProfile != null) {
          await _saveFcmToken();
        }
      }

      notifyListeners();
    });

    initialized = true;
  }

  Future<String?> forgotPassword(String email) async {
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      return null; // success
    } catch (e) {
      return e.toString();
    }
  }

  Future<String?> sendPasswordReset(String email) async {
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  // LOAD USER PROFILE FROM FIRESTORE
  Future<void> loadUserProfile(String uid) async {
    final doc = await _firestore.collection("users").doc(uid).get();
    if (doc.exists) {
      final data = Map<String, dynamic>.from(doc.data()!);

      // Fetch company name from businesses collection
      final businessId = data['businessId'];
      if (businessId != null) {
        final bizSnap =
            await _firestore
                .collection("businesses")
                .where("companyCode", isEqualTo: businessId)
                .limit(1)
                .get();
        if (bizSnap.docs.isNotEmpty) {
          data['companyName'] =
              bizSnap.docs.first.data()['companyName'] ?? businessId;
        }
      }

      // SANITIZE TIMESTAMP
      final safeData = _sanitizeForStorage(data);

      currentUserProfile = safeData;
      _storage.write("profile", safeData);
      print(_storage.read("profile"));
    }
  }

  // LOGIN USER
  Future<String?> login(String email, String password) async {
    try {
      final user = await _repo.login(email, password);
      currentUser = user;

      if (user != null) {
        _storage.write("uid", user.uid);
        await loadUserProfile(user.uid);
        await _saveFcmToken();
        notifyListeners();
      }
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  Future<String?> createBusinessAndAdmin({
    required String companyName,
    required String businessEmail,
    required String companyCode,
    required String adminName,
    required String adminPhone,
    required String adminAddress,
    required String password,
    String subscription = 'free',
  }) async {
    return "Account registration for businesses is not available in-app.";
  }

  // REGISTER USER AND SAVE PROFILE
  Future<String?> registerUser({
    required String name,
    required String phone,
    required String email,
    required String homeAddress,
    required String password,
    required String role,
    String? companyCode,
  }) async {
    try {
      // ----------------------------------------------------
      // 1️⃣ IF COMPANY CODE PROVIDED, CHECK IF COMPANY EXISTS
      // ----------------------------------------------------
      if (companyCode != null && companyCode.isNotEmpty) {
        final companySnap =
            await _firestore
                .collection("businesses")
                .where("companyCode", isEqualTo: companyCode)
                .limit(1)
                .get();

        if (companySnap.docs.isEmpty) {
          return "Invalid company code.";
        }

        // Check if user is pre-registered (employee invitation) logic here...
        // For simplicity in this new flow, we might just allow direct join or strict check.
        // Keeping strict check for now as per previous logic:
        final existingUserSnap =
            await _firestore
                .collection("users")
                .where("businessId", isEqualTo: companyCode)
                .where("name", isEqualTo: name)
                .where("email", isEqualTo: email)
                .limit(1)
                .get();

        if (existingUserSnap.docs.isNotEmpty) {
          // User exists as employee placeholder, upgrade them
          final userDocRef = existingUserSnap.docs.first.reference;
          final user = await _repo.register(email, password);
          if (user == null) return "Registration failed.";

          currentUser = user;
          _storage.write("uid", user.uid);

          await userDocRef.set({
            "uid": user.uid,
            "name": name,
            "phone": phone,
            "email": email,
            "homeAddress": homeAddress,
            "role": role,
            "businessId": companyCode,
            "createdAt": FieldValue.serverTimestamp(),
            "organizations": FieldValue.arrayUnion([
              {
                "id": companyCode,
                "name":
                    companySnap.docs.first.data()['companyName'] ?? companyCode,
                "role": role,
              },
            ]),
          }, SetOptions(merge: true));

          await loadUserProfile(user.uid);
          await _saveFcmToken();
          notifyListeners();
          return null;
        } else {
          // New user trying to join business?
          // If strict mode, return "Not registered".
          // If loose mode (new request), allow.
          // Let's stick to previous strict logic:
          return "You are not listed as an employee for this company code. Contract your admin.";
        }
      }

      // ----------------------------------------------------
      // 2️⃣ REGISTER NEW USER (NO BUSINESS YET)
      // ----------------------------------------------------
      final user = await _repo.register(email, password);
      if (user == null) return "Registration failed.";

      currentUser = user;
      _storage.write("uid", user.uid);

      final profileData = {
        "uid": user.uid,
        "name": name,
        "phone": phone,
        "email": email,
        "homeAddress": homeAddress,
        "role": role,
        "businessId": null, // No active business
        "createdAt": FieldValue.serverTimestamp(),
        "organizations": [], // Empty list
      };

      await _firestore.collection("users").doc(user.uid).set(profileData);
      await loadUserProfile(user.uid);
      await _saveFcmToken();
      notifyListeners();

      return null;
    } catch (e) {
      return e.toString();
    }
  }

  // CREATE NEW ORGANIZATION (Within App)
  Future<String?> createOrganization({
    required String companyName,
    required String businessEmail,
    required String companyCode,
  }) async {
    final user = currentUser;
    if (user == null) return "Not logged in";

    try {
      // Check if company code already exists
      final existingBiz =
          await _firestore
              .collection("businesses")
              .where("companyCode", isEqualTo: companyCode)
              .limit(1)
              .get();

      if (existingBiz.docs.isNotEmpty) {
        return "A business with this company code already exists.";
      }

      // Create the business document
      final bizRef = _firestore.collection("businesses").doc();
      await bizRef.set({
        "companyName": companyName,
        "businessEmail": businessEmail,
        "companyCode": companyCode,
        "ownerId": user.uid,
        "createdAt": FieldValue.serverTimestamp(),
        "subscription": "free",
      });

      // Add to user's organizations list
      List currentOrgs = (currentUserProfile?['organizations'] as List?) ?? [];

      currentOrgs.add({
        "id": companyCode,
        "name": companyName,
        "role": "super_admin",
      });

      await _firestore.collection("users").doc(user.uid).update({
        "organizations": currentOrgs,
      });

      if (currentUserProfile != null) {
        currentUserProfile!['organizations'] = currentOrgs;
        _storage.write("profile", currentUserProfile);
      }

      // Switch to the new organization
      await switchOrganization(companyCode);

      notifyListeners();
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  // REQUEST ORGANIZATION DELETION (Admin Only)
  Future<String?> requestOrganizationDeletion({
    required String companyCode,
    required String reason,
  }) async {
    final user = currentUser;
    if (user == null) return "Not logged in";

    try {
      // Check if user is admin for this organization
      List orgs = (currentUserProfile?['organizations'] as List?) ?? [];
      final targetOrg = orgs.firstWhere(
        (o) => o['id'] == companyCode,
        orElse: () => null,
      );

      if (targetOrg == null) return "Organization not found in your account.";
      if (targetOrg['role'] != 'admin' && targetOrg['role'] != 'super_admin') {
        return "Only admins can request organization deletion.";
      }

      // Check if a pending request already exists
      final existingRequest =
          await _firestore
              .collection("deletion_requests")
              .where("companyCode", isEqualTo: companyCode)
              .where("status", isEqualTo: "pending")
              .limit(1)
              .get();

      if (existingRequest.docs.isNotEmpty) {
        return "A deletion request for this organization is already pending.";
      }

      // Submit deletion request
      await _firestore.collection("deletion_requests").add({
        "companyCode": companyCode,
        "companyName": targetOrg['name'],
        "requestedBy": user.uid,
        "requestedByEmail": user.email,
        "requestedByName": currentUserProfile?['name'] ?? '',
        "reason": reason,
        "status": "pending",
        "requestedAt": FieldValue.serverTimestamp(),
      });

      notifyListeners();
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  // GET ORGANIZATION MEMBERS
  Future<List<Map<String, dynamic>>> getOrganizationMembers(
    String companyCode,
  ) async {
    try {
      final snap =
          await _firestore
              .collection("users")
              .where("businessId", isEqualTo: companyCode)
              .get();

      return snap.docs.map((doc) {
        final data = Map<String, dynamic>.from(doc.data());
        data['docId'] = doc.id;
        return data;
      }).toList();
    } catch (e) {
      print("Error fetching members: $e");
      return [];
    }
  }

  // CHANGE USER ROLE
  // Role hierarchy: super_admin > admin > user
  // Rules:
  //   - super_admin can promote user → admin
  //   - super_admin can promote admin → super_admin (own role becomes admin)
  //   - super_admin can demote admin → user
  //   - admin can promote user → admin
  //   - admin CANNOT promote to super_admin
  //   - admin CANNOT demote super_admin
  //   - nobody can demote themselves
  Future<String?> changeUserRole({
    required String targetUserId,
    required String companyCode,
    required String newRole,
  }) async {
    final user = currentUser;
    if (user == null) return "Not logged in";
    if (user.uid == targetUserId) return "You cannot change your own role.";

    try {
      // Get my role for this org
      List myOrgs = (currentUserProfile?['organizations'] as List?) ?? [];
      final myOrg = myOrgs.firstWhere(
        (o) => o['id'] == companyCode,
        orElse: () => null,
      );
      if (myOrg == null) return "You are not part of this organization.";
      final myRole = myOrg['role'] as String?;

      // Get target user's profile
      final targetDoc =
          await _firestore.collection("users").doc(targetUserId).get();
      if (!targetDoc.exists) return "User not found.";
      final targetData = targetDoc.data()!;

      // Get target's role in this org
      List targetOrgs = (targetData['organizations'] as List?) ?? [];
      final targetOrg = targetOrgs.firstWhere(
        (o) => o['id'] == companyCode,
        orElse: () => null,
      );
      if (targetOrg == null) return "Target user not in this organization.";
      final targetCurrentRole = targetOrg['role'] as String?;

      // Enforce role hierarchy
      if (myRole == 'admin') {
        // admin can only promote user → admin
        if (targetCurrentRole == 'super_admin') {
          return "Admins cannot change a super admin's role.";
        }
        if (newRole == 'super_admin') {
          return "Only a super admin can promote to super admin.";
        }
      } else if (myRole != 'super_admin') {
        return "You do not have permission to change roles.";
      }

      // If super_admin promotes someone to super_admin, swap roles
      if (myRole == 'super_admin' && newRole == 'super_admin') {
        // Demote myself to admin
        for (var org in myOrgs) {
          if (org['id'] == companyCode) {
            org['role'] = 'admin';
            break;
          }
        }
        await _firestore.collection("users").doc(user.uid).update({
          "organizations": myOrgs,
          "role": 'admin',
        });
        if (currentUserProfile != null) {
          currentUserProfile!['organizations'] = myOrgs;
          currentUserProfile!['role'] = 'admin';
          _storage.write("profile", currentUserProfile);
        }
      }

      // Update target user's role in their organizations array
      for (var org in targetOrgs) {
        if (org['id'] == companyCode) {
          org['role'] = newRole;
          break;
        }
      }

      // Update target's top-level role if this is their active org
      Map<String, dynamic> updateData = {"organizations": targetOrgs};
      if (targetData['businessId'] == companyCode) {
        updateData['role'] = newRole;
      }

      await _firestore.collection("users").doc(targetUserId).update(updateData);

      notifyListeners();
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  // SWITCH ORGANIZATION
  Future<void> switchOrganization(String orgId) async {
    final user = currentUser;
    if (user == null) return;

    // Get org details from local profile 'organizations' list or fetch
    List orgs = (currentUserProfile?['organizations'] as List?) ?? [];
    final targetOrg = orgs.firstWhere(
      (o) => o['id'] == orgId,
      orElse: () => null,
    );

    if (targetOrg == null) return;

    await _firestore.collection("users").doc(user.uid).update({
      "businessId": orgId,
      "companyName": targetOrg['name'],
      "role": targetOrg['role'],
    });

    await loadUserProfile(user.uid);
    notifyListeners();
  }

  // UPLOAD PROFILE IMAGE
  Future<String?> uploadProfileImage({
    required Uint8List bytes,
    required String fileName,
  }) async {
    try {
      if (currentUser == null) return "No user logged in";
      String uid = currentUser!.uid;

      // 1. Upload to Storage
      final ref = FirebaseStorage.instance
          .ref()
          .child("profile_images")
          .child(
            "$uid.jpg",
          ); // Force jpg extension for consistency or use fileName extension

      // Upload raw data
      await ref.putData(bytes, SettableMetadata(contentType: 'image/jpeg'));
      final url = await ref.getDownloadURL();

      // 2. Update Firestore
      await _firestore.collection("users").doc(uid).update({"photoURL": url});

      // 3. Update Local State
      if (currentUserProfile != null) {
        currentUserProfile!["photoURL"] = url;
        _storage.write("profile", currentUserProfile);
        notifyListeners();
      }

      return null;
    } catch (e) {
      return e.toString();
    }
  }

  // ---------------------------------------------------------------------------
  // JOIN ORGANIZATION LOGIC
  // ---------------------------------------------------------------------------

  // Find Pending Invitations (users collection where email matches but uid is null)
  Future<List<Map<String, dynamic>>> findPendingInvitations() async {
    final user = currentUser;
    if (user == null || user.email == null) return [];

    try {
      // Find all user records with my email but NO UID (created by admins)
      final snap =
          await _firestore
              .collection("users")
              .where("email", isEqualTo: user.email)
              .where("uid", isNull: true)
              .get();

      List<Map<String, dynamic>> invitations = [];

      for (var doc in snap.docs) {
        final data = doc.data();
        final businessId = data['businessId'];

        if (businessId != null) {
          String companyName = "Unknown Business";
          try {
            // Try to fetch business name
            final bizSnap =
                await _firestore.collection("businesses").doc(businessId).get();
            if (bizSnap.exists) {
              companyName = bizSnap.data()?['name'] ?? companyName;
            }
          } catch (_) {}

          invitations.add({
            "id": doc.id,
            "businessId": businessId,
            "companyName": companyName,
            "role": data['role'] ?? 'user',
            "name": data['name'],
          });
        }
      }
      return invitations;
    } catch (e) {
      print("Error finding invitations: $e");
      return [];
    }
  }

  // Join an Organization
  Future<String?> joinOrganization({
    required String pendingUserDocId,
    required String businessId,
    required String role,
    required String companyName,
  }) async {
    final user = currentUser;
    if (user == null) return "Not logged in";

    try {
      // 1. Update the pending user document with my UID
      await _firestore.collection("users").doc(pendingUserDocId).update({
        "uid": user.uid,
        "email": user.email,
        "photoURL": user.photoURL ?? "",
      });

      // 2. Add to my local 'organizations' list in my MAIN user profile
      List currentOrgs = (currentUserProfile?['organizations'] as List?) ?? [];

      final alreadyExists = currentOrgs.any((o) => o['id'] == businessId);

      if (!alreadyExists) {
        currentOrgs.add({"id": businessId, "name": companyName, "role": role});

        await _firestore.collection("users").doc(user.uid).update({
          "organizations": currentOrgs,
        });

        if (currentUserProfile != null) {
          currentUserProfile!['organizations'] = currentOrgs;
          _storage.write("profile", currentUserProfile);
        }

        // Switch to it immediately
        await switchOrganization(businessId);
      }

      notifyListeners();
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  // DELETE ACCOUNT (Apple App Store Guideline 5.1.1(v))
  Future<String?> deleteAccount(String password) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return "No user logged in.";

      // 1️⃣ Re-authenticate (Firebase requires recent auth for deletion)
      final credential = EmailAuthProvider.credential(
        email: user.email!,
        password: password,
      );
      await user.reauthenticateWithCredential(credential);

      // 2️⃣ Delete user document from Firestore
      await _firestore.collection("users").doc(user.uid).delete();

      // 3️⃣ Delete profile image from Storage (if exists)
      try {
        await FirebaseStorage.instance
            .ref()
            .child("profile_images")
            .child("${user.uid}.jpg")
            .delete();
      } catch (_) {
        // Ignore if no profile image exists
      }

      // 4️⃣ Delete Firebase Auth account
      await user.delete();

      // 5️⃣ Clear local state
      _storage.erase();
      currentUser = null;
      currentUserProfile = null;
      notifyListeners();

      return null; // success
    } on FirebaseAuthException catch (e) {
      if (e.code == 'wrong-password') {
        return "Incorrect password. Please try again.";
      }
      return e.message ?? "Authentication error.";
    } catch (e) {
      return e.toString();
    }
  }

  // LOGOUT
  Future<void> logout() async {
    await _removeFcmToken();
    await _repo.logout();
    _storage.erase();
    currentUser = null;
    currentUserProfile = null;
    notifyListeners();
  }

  bool get isLoggedIn => currentUser != null;

  // UPDATE USER PROFILE
  Future<String?> updateUserProfile({
    required String name,
    required String phone,
  }) async {
    try {
      final uid = currentUser?.uid;
      if (uid == null) return "User not logged in";

      await _firestore.collection("users").doc(uid).update({
        "name": name,
        "phone": phone,
      });

      // Update local state
      if (currentUserProfile != null) {
        currentUserProfile!['name'] = name;
        currentUserProfile!['phone'] = phone;
        _storage.write("profile", currentUserProfile);
        notifyListeners();
      }

      await loadUserProfile(uid);
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  // CHANGE PASSWORD
  Future<String?> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return "User not logged in";

      final email = user.email;
      if (email == null) return "User email not found";

      // Re-authenticate
      final cred = EmailAuthProvider.credential(
        email: email,
        password: currentPassword,
      );

      await user.reauthenticateWithCredential(cred);
      await user.updatePassword(newPassword);

      return null;
    } catch (e) {
      return e.toString();
    }
  }
}
