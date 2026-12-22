from django.contrib import admin
from django.urls import path, include

from apps.core.views import HealthCheckView

urlpatterns = [
    path('admin/', admin.site.urls),

    # Health check (load balancer / uptime probe)
    path('api/health/', HealthCheckView.as_view(), name='health-check'),

    # API Endpoints
    path('api/', include('apps.accounts.urls')),
    path('api/', include('apps.departments.urls')),
    path('api/', include('apps.shifts.urls')),
    path('api/', include('apps.staff.urls')),
    path('api/', include('apps.attendance.urls')),
    path('api/', include('apps.advances.urls')),
    path('api/', include('apps.payroll.urls')),
    path('api/', include('apps.dashboard.urls')),
]
