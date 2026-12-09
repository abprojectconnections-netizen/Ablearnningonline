import 'package:flutter/foundation.dart';
import '../../../core/network/rest_exception.dart';
import '../data/auth_repository.dart';

class RegisterController extends ChangeNotifier {
  RegisterController({AuthRepository? repository})
      : _repository = repository ?? AuthRepository();

  final AuthRepository _repository;

  bool isLoading = false;
  String? errorMessage;

  // Future<String?> register({
  //   required String name,
  //   required String email,
  //   required String password,
  // }) async {
  //   isLoading = true;
  //   errorMessage = null;
  //   notifyListeners();

  //   try {
  //     await _repository.register(name: name, email: email, password: password);
  //     isLoading = false;
  //     notifyListeners();
  //     return null;
  //   } catch (e) {
  //     isLoading = false;
  //     errorMessage = 'Registration failed. Please check your details and try again.';
  //     notifyListeners();
  //     return errorMessage;
  //   }
  // }

  Future<String?> register({
    required String firstName,
    required String lastName,
    required String email,
    required String password,
  }) async {
    isLoading = true;
    errorMessage = null;
    notifyListeners();

    try {
      await _repository.register(
        firstName: firstName,
        lastName: lastName,
        email: email,
        password: password,
      );
      isLoading = false;
      notifyListeners();
      return null;
    } on RestException catch (error) {
      isLoading = false;
      errorMessage = error.message;
      notifyListeners();
      return errorMessage;
    } catch (_) {
      isLoading = false;
      errorMessage = 'สมัครสมาชิกไม่สำเร็จ กรุณาลองใหม่อีกครั้ง';
      notifyListeners();
      return errorMessage;
    }
  }
}
