from django.urls import include, path
from rest_framework.routers import DefaultRouter

from .views import (
    AuthStatusView,
    CurrentUserView,
    EmailOTPResendView,
    EmailOTPVerifyView,
    FirebaseLoginView,
    LogoutView,
    ManagerProvisionUserView,
    NotificationViewSet,
    OnboardingRegisterView,
    PasswordChangedView,
    PhoneSyncView,
    RegisterInitView,
    RegistrationRequestViewSet,
    UserViewSet,
)

router = DefaultRouter()
router.register(r'users', UserViewSet, basename='user')
router.register(r'onboarding/registrations', RegistrationRequestViewSet, basename='registration-request')
router.register(r'notifications', NotificationViewSet, basename='notification')

urlpatterns = [
    # Registration, OTP Verification & Manager-Approval Onboarding
    path('auth/register/init/', RegisterInitView.as_view(), name='auth_register_init'),
    path('auth/onboarding/', OnboardingRegisterView.as_view(), name='auth_onboarding'),
    path('auth/email-otp/verify/', EmailOTPVerifyView.as_view(), name='auth_email_otp_verify'),
    path('auth/email-otp/resend/', EmailOTPResendView.as_view(), name='auth_email_otp_resend'),
    path('auth/phone/sync/', PhoneSyncView.as_view(), name='auth_phone_sync'),
    path('auth/status/', AuthStatusView.as_view(), name='auth_status'),
    path('auth/password-changed/', PasswordChangedView.as_view(), name='auth_password_changed'),

    # Session & Profile (supporting both /auth/* and legacy /login/ /me/ paths)
    path('auth/login/', FirebaseLoginView.as_view(), name='auth_login'),
    path('login/', FirebaseLoginView.as_view(), name='login'),
    path('auth/logout/', LogoutView.as_view(), name='auth_logout'),
    path('auth/me/', CurrentUserView.as_view(), name='auth_me'),
    path('me/', CurrentUserView.as_view(), name='me'),

    # Manager/Admin direct user + staff provisioning
    path('onboarding/users/create/', ManagerProvisionUserView.as_view(), name='onboarding_user_create'),

    # Routers: /users/, /onboarding/registrations/, /notifications/
    path('', include(router.urls)),
]
