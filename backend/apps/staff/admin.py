from django.contrib import admin
from .models import Staff, StaffSalaryHistory


@admin.register(Staff)
class StaffAdmin(admin.ModelAdmin):
    list_display = ('employee_code', 'full_name', 'user', 'department', 'designation', 'monthly_salary', 'status')
    search_fields = ('employee_code', 'full_name', 'phone', 'user__username')
    list_filter = ('department', 'shift', 'status', 'salary_type')
    raw_id_fields = ('user',)


@admin.register(StaffSalaryHistory)
class StaffSalaryHistoryAdmin(admin.ModelAdmin):
    list_display = ('staff', 'monthly_salary', 'effective_from', 'changed_by', 'created_at')
    search_fields = ('staff__employee_code', 'staff__full_name', 'reason')
    list_filter = ('effective_from', 'created_at')
