from django.urls import include, path
from rest_framework.routers import DefaultRouter

from .views import (
    AuthStatusView,
    CurrentUserView,
    FirebaseLoginView,
    LogoutView,
    ManagerProvisionUserView,
    NotificationViewSet,
    PasswordChangedView,
    RegisterInitView,
    RegistrationRequestViewSet,
    UserViewSet,
)

router = DefaultRouter()
router.register(r'users', UserViewSet, basename='user')
router.register(r'onboarding/registrations', RegistrationRequestViewSet, basename='registration-request')
router.register(r'notifications', NotificationViewSet, basename='notification')

urlpatterns = [
    # Self-registration onboarding & Firebase status
    path('auth/register/init/', RegisterInitView.as_view(), name='auth_register_init'),
    path('auth/onboarding/', RegisterInitView.as_view(), name='auth_onboarding'),
    path('auth/status/', AuthStatusView.as_view(), name='auth_status'),
    path('auth/password-changed/', PasswordChangedView.as_view(), name='auth_password_changed'),

    # Session & Profile (/me and /auth/me)
    path('auth/login/', FirebaseLoginView.as_view(), name='auth_login'),
    path('login/', FirebaseLoginView.as_view(), name='login'),
    path('auth/logout/', LogoutView.as_view(), name='auth_logout'),
    path('auth/me/', CurrentUserView.as_view(), name='auth_me'),
    path('me/', CurrentUserView.as_view(), name='me'),

    # Manager direct user + staff provisioning (Flow B)
    path('onboarding/users/create/', ManagerProvisionUserView.as_view(), name='onboarding_user_create'),

    # Routers: /users/, /onboarding/registrations/, /notifications/
    path('', include(router.urls)),
]
