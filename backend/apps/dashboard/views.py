from decimal import Decimal
from django.db.models import Sum
from django.utils import timezone
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.advances.models import AdvanceSalary
from apps.attendance.models import Attendance
from apps.core.permissions import IsManagerOrAdmin, IsUserRoleOrAbove, get_linked_staff, is_admin_user
from apps.departments.models import Department
from apps.payroll.models import Payroll
from apps.payroll.serializers import CanonicalPayrollSerializer
from apps.shifts.models import Shift
from apps.staff.models import Staff
from apps.staff.serializers import StaffDetailSerializer


class DashboardKPIView(APIView):
    """
    Returns aggregated factory KPIs for Managers and Admins only.
    USER role accounts are denied access (use `/api/dashboard/me/` instead).
    """
    permission_classes = [IsManagerOrAdmin]

    def get(self, request):
        today = timezone.localdate()
        current_month = today.month
        current_year = today.year

        staff_qs = Staff.objects.all()
        dept_qs = Department.objects.filter(is_active=True)
        today_records = Attendance.objects.filter(date=today)
        month_payrolls = Payroll.objects.filter(month=current_month, year=current_year)
        month_advances = AdvanceSalary.objects.filter(
            date__month=current_month,
            date__year=current_year,
            status__in=[AdvanceSalary.Status.APPROVED, AdvanceSalary.Status.DEDUCTED],
        )

        if not is_admin_user(request.user):
            staff_qs = staff_qs.exclude(user__role='MANAGER').exclude(department__name__iexact='Manager')
            dept_qs = dept_qs.exclude(name__iexact='Manager')
            today_records = today_records.exclude(staff__user__role='MANAGER').exclude(staff__department__name__iexact='Manager')
            month_payrolls = month_payrolls.exclude(staff__user__role='MANAGER').exclude(staff__department__name__iexact='Manager')
            month_advances = month_advances.exclude(staff__user__role='MANAGER').exclude(staff__department__name__iexact='Manager')

        total_active_staff = staff_qs.filter(status=Staff.Status.ACTIVE).count()
        total_inactive_staff = staff_qs.filter(status=Staff.Status.INACTIVE).count()
        total_departments = dept_qs.count()
        total_shifts = Shift.objects.filter(is_active=True).count()
        present_today = today_records.filter(status=Attendance.Status.PRESENT).count()
        half_day_today = today_records.filter(status=Attendance.Status.HALF_DAY).count()
        absent_today = today_records.filter(status=Attendance.Status.ABSENT).count()
        leave_today = today_records.filter(status=Attendance.Status.LEAVE).count()
        today_ot_hours = today_records.aggregate(total_ot=Sum('overtime_hours'))['total_ot'] or Decimal('0.00')
        unmarked_today = max(0, total_active_staff - today_records.count())

        payload = {
            "factory_overview": {
                "total_active_staff": total_active_staff,
                "total_inactive_staff": total_inactive_staff,
                "total_departments": total_departments,
                "total_shifts": total_shifts,
            },
            "today_attendance": {
                "date": today.strftime('%Y-%m-%d'),
                "present": present_today,
                "half_day": half_day_today,
                "absent": absent_today,
                "leave": leave_today,
                "unmarked": unmarked_today,
                "total_overtime_hours": float(today_ot_hours),
            },
        }

        total_payroll_net = month_payrolls.aggregate(total=Sum('net_salary'))['total'] or Decimal('0.00')
        finalized_count = month_payrolls.filter(status=Payroll.Status.FINALIZED).count()
        draft_count = month_payrolls.filter(status=Payroll.Status.DRAFT).count()

        total_advances_amount = month_advances.aggregate(total=Sum('amount'))['total'] or Decimal('0.00')

        payload["current_month_payroll"] = {
            "month": current_month,
            "year": current_year,
            "total_net_payable": float(total_payroll_net),
            "finalized_records": finalized_count,
            "draft_records": draft_count,
            "total_advances_disbursed": float(total_advances_amount),
        }

        return Response(payload)


class DashboardMeView(APIView):
    """
    Personal self-service dashboard endpoint for the authenticated linked staff member.
    Never accepts a client-supplied staff ID or exposes any coworker metrics.
    """
    permission_classes = [IsUserRoleOrAbove]

    def get(self, request):
        staff = get_linked_staff(request.user)
        today = timezone.localdate()
        current_month = today.month
        current_year = today.year

        today_att = Attendance.objects.filter(staff=staff, date=today).first()
        month_atts = Attendance.objects.filter(
            staff=staff,
            date__month=current_month,
            date__year=current_year,
        )
        present_days = month_atts.filter(status=Attendance.Status.PRESENT).count()
        half_days = month_atts.filter(status=Attendance.Status.HALF_DAY).count()
        absent_days = month_atts.filter(status=Attendance.Status.ABSENT).count()
        leave_days = month_atts.filter(status=Attendance.Status.LEAVE).count()
        agg = month_atts.aggregate(
            ot_hours=Sum('overtime_hours'),
            ot_payment=Sum('overtime_payment_amount'),
        )
        ot_hours = agg['ot_hours'] or Decimal('0.00')
        ot_payment = agg['ot_payment'] or Decimal('0.00')
        paid_days = Decimal(present_days) + Decimal(half_days) * Decimal('0.5')

        own_payroll = Payroll.objects.filter(
            staff=staff,
            month=current_month,
            year=current_year,
        ).select_related('staff', 'staff__department', 'staff__shift').first()

        month_advances = AdvanceSalary.objects.filter(
            staff=staff,
            date__month=current_month,
            date__year=current_year,
            status__in=[AdvanceSalary.Status.APPROVED, AdvanceSalary.Status.DEDUCTED],
        )
        total_advances = month_advances.aggregate(total=Sum('amount'))['total'] or Decimal('0.00')

        return Response({
            "profile": StaffDetailSerializer(staff, context={'request': request}).data,
            "today_attendance": {
                "date": today.strftime('%Y-%m-%d'),
                "status": today_att.status if today_att else "UNMARKED",
                "overtime_hours": str(today_att.overtime_hours) if today_att else "0.00",
                "overtime_payment_amount": str(today_att.overtime_payment_amount) if today_att else "0.00",
                "remarks": today_att.remarks if today_att else "",
            },
            "current_month_attendance": {
                "month": current_month,
                "year": current_year,
                "days_present": present_days,
                "days_half_day": half_days,
                "days_absent": absent_days,
                "days_leave": leave_days,
                "paid_days": str(paid_days.quantize(Decimal('0.01'))),
                "overtime_hours": str(Decimal(ot_hours).quantize(Decimal('0.01'))),
                "overtime_payment_amount": str(Decimal(ot_payment).quantize(Decimal('0.01'))),
            },
            "current_month_payroll": (
                CanonicalPayrollSerializer(own_payroll).data if own_payroll else None
            ),
            "current_month_advances": {
                "count": month_advances.count(),
                "total_amount": str(Decimal(total_advances).quantize(Decimal('0.01'))),
            },
        })
