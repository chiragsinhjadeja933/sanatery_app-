from rest_framework.throttling import SimpleRateThrottle


class AuthRateThrottle(SimpleRateThrottle):
    scope = 'auth'

    def get_cache_key(self, request, view):
        ident = self.get_ident(request)
        return self.cache_format % {'scope': self.scope, 'ident': ident}


class OTPRequestThrottle(SimpleRateThrottle):
    scope = 'otp_request'

    def get_cache_key(self, request, view):
        uid = getattr(request, 'firebase_uid', None) or self.get_ident(request)
        return self.cache_format % {'scope': self.scope, 'ident': uid}


class OTPVerifyThrottle(SimpleRateThrottle):
    scope = 'otp_verify'

    def get_cache_key(self, request, view):
        uid = getattr(request, 'firebase_uid', None) or self.get_ident(request)
        return self.cache_format % {'scope': self.scope, 'ident': uid}
