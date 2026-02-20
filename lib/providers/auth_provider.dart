import 'package:flutter/material.dart';
import 'package:get_storage/get_storage.dart';
import 'package:firebase_auth/firebase_auth.dart';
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
    try {
      // 1️⃣ Check if email already exists (Auth)
      final methods = await FirebaseAuth.instance.fetchSignInMethodsForEmail(
        businessEmail,
      );

      if (methods.isNotEmpty) return "This email already exists.";

      // 2️⃣ Check if company code is unique
      final existing =
          await _firestore
              .collection("businesses")
              .where("companyCode", isEqualTo: companyCode)
              .limit(1)
              .get();
      if (existing.docs.isNotEmpty) return "Company code already exists.";

      // 3️⃣ Register admin user in Firebase Auth
      final user = await _repo.register(businessEmail, password);
      if (user == null) return "Failed to create admin user.";

      currentUser = user;
      _storage.write("uid", user.uid);

      // 4️⃣ Create Admin Profile WITH FINAL businessId = companyCode
      final profile = {
        "uid": user.uid,
        "name": adminName,
        "phone": adminPhone,
        "email": businessEmail,
        "homeAddress": adminAddress,
        "role": "super_admin",
        "businessId": companyCode, // final, no need to update later
        "companyName": companyName,
        "createdAt": FieldValue.serverTimestamp(),
      };

      await _firestore.collection("users").doc(user.uid).set(profile);

      // Save to local storage
      await loadUserProfile(user.uid);

      notifyListeners();

      // 5️⃣ Create the business
      await _firestore.collection("businesses").add({
        "companyName": companyName,
        "businessEmail": businessEmail,
        "companyCode": companyCode,
        "subscription": {
          "plan": subscription,
          "status": "active",
          "updatedAt": FieldValue.serverTimestamp(),
        },
        "createdAt": FieldValue.serverTimestamp(),
      });

      return null;
    } catch (e) {
      return e.toString();
    }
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
    required String adminName,
    required String adminPhone,
    required String adminAddress,
  }) async {
    final user = currentUser;
    if (user == null) return "User not logged in";

    try {
      // Check uniqueness
      final existing =
          await _firestore
              .collection("businesses")
              .where("companyCode", isEqualTo: companyCode)
              .limit(1)
              .get();
      if (existing.docs.isNotEmpty) return "Company code already taken.";

      // Create Business
      await _firestore.collection("businesses").add({
        "companyName": companyName,
        "businessEmail": businessEmail,
        "companyCode": companyCode,
        "subscription": {
          "plan": "free",
          "status": "active",
          "updatedAt": FieldValue.serverTimestamp(),
        },
        "createdAt": FieldValue.serverTimestamp(),
        "createdBy": user.uid,
      });

      // Add to User's Organizations & Set as Active
      final orgEntry = {
        "id": companyCode,
        "name": companyName,
        "role": "super_admin",
      };

      await _firestore.collection("users").doc(user.uid).set({
        "businessId": companyCode, // Set as active
        "companyName": companyName,
        "role": "super_admin",
        "organizations": FieldValue.arrayUnion([orgEntry]),
      }, SetOptions(merge: true));

      // Refresh Profile
      await loadUserProfile(user.uid);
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
