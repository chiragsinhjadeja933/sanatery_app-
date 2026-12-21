from django.urls import path
from .views import DashboardKPIView, DashboardMeView

urlpatterns = [
    path('dashboard/', DashboardKPIView.as_view(), name='dashboard_overview'),
    path('dashboard/kpi/', DashboardKPIView.as_view(), name='dashboard_kpi'),
    path('dashboard/me/', DashboardMeView.as_view(), name='dashboard_me'),
]
