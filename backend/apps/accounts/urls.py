from django.urls import include, path
from rest_framework.routers import DefaultRouter

from .views import (
    AuthStatusView,
    CurrentUserView,
    EmailOTPResendView,
    EmailOTPVerifyView,
    FirebaseLoginView,
    LogoutView,
    PhoneSyncView,
    RegisterInitView,
    UserViewSet,
)

router = DefaultRouter()
router.register(r'users', UserViewSet, basename='user')

urlpatterns = [
    # Registration & Verification
    path('auth/register/init/', RegisterInitView.as_view(), name='auth_register_init'),
    path('auth/email-otp/verify/', EmailOTPVerifyView.as_view(), name='auth_email_otp_verify'),
    path('auth/email-otp/resend/', EmailOTPResendView.as_view(), name='auth_email_otp_resend'),
    path('auth/phone/sync/', PhoneSyncView.as_view(), name='auth_phone_sync'),
    path('auth/status/', AuthStatusView.as_view(), name='auth_status'),

    # Session & Profile (supporting both /auth/* and legacy /login/ /me/ paths)
    path('auth/login/', FirebaseLoginView.as_view(), name='auth_login'),
    path('login/', FirebaseLoginView.as_view(), name='login'),
    path('auth/logout/', LogoutView.as_view(), name='auth_logout'),
    path('auth/me/', CurrentUserView.as_view(), name='auth_me'),
    path('me/', CurrentUserView.as_view(), name='me'),

    # Admin-only user & role management
    path('', include(router.urls)),
]
