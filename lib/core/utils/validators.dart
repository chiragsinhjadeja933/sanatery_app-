class Validators {
  static final RegExp _emailRegex = RegExp(
    r'^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$',
  );
  static final RegExp _e164Regex = RegExp(r'^\+[1-9]\d{7,14}$');
  static final RegExp _indianMobileRegex = RegExp(r'^[6-9]\d{9}$');
  static final RegExp _otpRegex = RegExp(r'^\d{6}$');
  static final RegExp _upperRegex = RegExp(r'[A-Z]');
  static final RegExp _lowerRegex = RegExp(r'[a-z]');
  static final RegExp _digitRegex = RegExp(r'\d');
  static final RegExp _specialRegex = RegExp(r'[^A-Za-z0-9]');

  static String? requiredField(String? value, [String fieldName = 'This field']) {
    if (value == null || value.trim().isEmpty) {
      return '$fieldName is required';
    }
    return null;
  }

  static String? fullNameField(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Full name is required';
    }
    if (trimmed.length < 2) {
      return 'Full name must be at least 2 characters';
    }
    if (trimmed.length > 100) {
      return 'Full name cannot exceed 100 characters';
    }
    return null;
  }

  static String? emailField(String? value) {
    final normalized = normalizeEmail(value ?? '');
    if (normalized.isEmpty) {
      return 'Email address is required';
    }
    if (!_emailRegex.hasMatch(normalized)) {
      return 'Enter a valid email address';
    }
    if (normalized.length > 254) {
      return 'Email address is too long';
    }
    return null;
  }

  static String normalizeEmail(String email) => email.trim().toLowerCase();

  static String? passwordRequiredField(String? value) {
    if (value == null || value.isEmpty) {
      return 'Password is required';
    }
    return null;
  }

  static String? passwordField(String? value) {
    if (value == null || value.isEmpty) {
      return 'Password is required';
    }
    if (value.length < 8) {
      return 'Password must be at least 8 characters';
    }
    if (!_upperRegex.hasMatch(value)) {
      return 'Include at least one uppercase letter';
    }
    if (!_lowerRegex.hasMatch(value)) {
      return 'Include at least one lowercase letter';
    }
    if (!_digitRegex.hasMatch(value)) {
      return 'Include at least one number';
    }
    if (!_specialRegex.hasMatch(value)) {
      return 'Include at least one special character';
    }
    return null;
  }

  static String? confirmPasswordField(String? value, String password) {
    if (value == null || value.isEmpty) {
      return 'Please confirm your password';
    }
    if (value != password) {
      return 'Passwords do not match';
    }
    return null;
  }

  static String? numericField(String? value, [String fieldName = 'Amount']) {
    if (value == null || value.trim().isEmpty) {
      return '$fieldName is required';
    }
    final numVal = double.tryParse(value);
    if (numVal == null) {
      return 'Please enter a valid number';
    }
    if (numVal < 0) {
      return '$fieldName cannot be negative';
    }
    return null;
  }

  /// Backward-compatible 10-digit/international phone validation used by staff/user forms.
  static String? phoneField(String? value) {
    return phoneE164Field(value);
  }

  /// Normalizes a phone string into E.164 format, defaulting to India (+91).
  static String normalizePhoneToE164(String raw, {String defaultCountryCode = '+91'}) {
    var compact = raw.trim().replaceAll(RegExp(r'[\s\-().]+'), '');
    if (compact.isEmpty) return '';
    if (compact.startsWith('00')) {
      compact = '+${compact.substring(2)}';
    }
    if (!compact.startsWith('+')) {
      var digits = compact.replaceAll(RegExp(r'\D'), '');
      if (digits.length == 11 && digits.startsWith('0') && defaultCountryCode == '+91') {
        digits = digits.substring(1);
      }
      if (defaultCountryCode == '+91' && digits.length == 10) {
        return '+91$digits';
      }
      if (digits.length == 10) {
        return '$defaultCountryCode$digits';
      }
      return '+$digits';
    }
    return compact;
  }

  static String? phoneE164Field(String? value, {String defaultCountryCode = '+91'}) {
    if (value == null || value.trim().isEmpty) {
      return 'Phone number is required';
    }
    final normalized = normalizePhoneToE164(value, defaultCountryCode: defaultCountryCode);
    if (!_e164Regex.hasMatch(normalized)) {
      return 'Enter a valid phone number';
    }
    if (normalized.startsWith('+91')) {
      final local = normalized.substring(3);
      if (local.length != 10 || !_indianMobileRegex.hasMatch(local)) {
        return 'Enter a valid 10-digit Indian mobile number';
      }
    }
    return null;
  }

  static String? otpField(String? value) {
    final cleaned = value?.trim() ?? '';
    if (cleaned.isEmpty) {
      return 'Verification code is required';
    }
    if (!_otpRegex.hasMatch(cleaned)) {
      return 'Enter the 6-digit numeric code';
    }
    return null;
  }
}
