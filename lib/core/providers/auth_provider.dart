import 'package:flutter/foundation.dart';
import '../api/api_errors.dart';
import '../api/auth_api.dart';
import '../config.dart';
import '../models/user_model.dart';
import '../push/fcm_service.dart';

enum AuthStatus { initial, loading, authenticated, unauthenticated, error }

class AuthProvider extends ChangeNotifier {
  AuthProvider({AuthApi? api}) : _api = api ?? AuthApi();

  final AuthApi _api;
  AuthStatus status = AuthStatus.initial;
  UserModel? user;
  String? errorMessage;

  bool get isAuthenticated => status == AuthStatus.authenticated;
  String? get authToken => _api.token;

  Future<void> _applyUserChip(UserModel u) async {
    final id = u.chipId.trim();
    if (id.isEmpty) return;
    await AppConfig.setChipId(id);
  }

  Future<void> checkAuthStatus() async {
    status = AuthStatus.loading;
    notifyListeners();
    try {
      user = await _api.loadSession();
      if (user != null) {
        await _applyUserChip(user!);
        status = AuthStatus.authenticated;
      } else {
        status = AuthStatus.unauthenticated;
      }
    } catch (_) {
      status = AuthStatus.unauthenticated;
    }
    notifyListeners();
  }

  Future<bool> login(String email, String password) async {
    status = AuthStatus.loading;
    errorMessage = null;
    notifyListeners();
    try {
      user = await _api.login(email, password);
      await _applyUserChip(user!);
      status = AuthStatus.authenticated;
      notifyListeners();
      if (FcmService.isSupportedPlatform) {
        await FcmService.instance.syncRegistration(authToken: _api.token);
      }
      return true;
    } catch (e) {
      errorMessage = friendlyError(e, 'Có lỗi xảy ra, vui lòng thử lại');
      status = AuthStatus.unauthenticated;
      notifyListeners();
      return false;
    }
  }

  Future<bool> register(
    String name,
    String email,
    String password, {
    required String chipId,
  }) async {
    status = AuthStatus.loading;
    errorMessage = null;
    notifyListeners();
    try {
      user = await _api.register(
        name: name,
        email: email,
        password: password,
        chipId: chipId,
      );
      await _applyUserChip(user!);
      status = AuthStatus.authenticated;
      notifyListeners();
      if (FcmService.isSupportedPlatform) {
        await FcmService.instance.syncRegistration(authToken: _api.token);
      }
      return true;
    } catch (e) {
      errorMessage = friendlyError(e, 'Có lỗi xảy ra, vui lòng thử lại');
      status = AuthStatus.unauthenticated;
      notifyListeners();
      return false;
    }
  }

  /// Đổi Chip ID: local + MongoDB.
  Future<bool> saveChipId(String chipId) async {
    errorMessage = null;
    try {
      await AppConfig.setChipId(chipId);
      if (status == AuthStatus.authenticated && _api.token != null) {
        user = await _api.updateChipId(chipId);
        notifyListeners();
      }
      if (FcmService.isSupportedPlatform) {
        await FcmService.instance.syncRegistration(authToken: _api.token);
      }
      return true;
    } catch (e) {
      errorMessage = friendlyError(e, 'Có lỗi xảy ra, vui lòng thử lại');
      notifyListeners();
      return false;
    }
  }

  Future<void> logout() async {
    if (FcmService.isSupportedPlatform) {
      await FcmService.instance.unregister(authToken: _api.token);
    }
    await _api.logout();
    user = null;
    status = AuthStatus.unauthenticated;
    notifyListeners();
  }
}
