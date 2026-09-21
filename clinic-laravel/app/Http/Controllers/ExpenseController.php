<?php

namespace App\Http\Controllers;

use App\Models\ActivityLog;
use App\Models\Expense;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;
use Illuminate\Validation\Rule;

class ExpenseController extends Controller
{
    public function index(Request $request)
    {
        $month = Carbon::parse(($request->query('month') ?: today()->format('Y-m')).'-01');
        $expenses = Expense::whereYear('spent_on', $month->year)->whereMonth('spent_on', $month->month)->orderByDesc('spent_on')->orderByDesc('id')->get();

        return view('expenses.index', ['expenses' => $expenses, 'month' => $month, 'total' => $expenses->sum('amount')]);
    }

    public function create()
    {
        return view('expenses.form', ['expense' => new Expense(['spent_on' => today(), 'category' => 'other', 'method' => 'cash'])]);
    }

    public function store(Request $request)
    {
        $expense = Expense::create($this->validated($request) + ['created_by' => $request->user()->id]);
        ActivityLog::record('expense.create', $expense, 'مصروف: '.$expense->description.' '.money($expense->amount));

        return redirect()->route('expenses.index')->with('success', 'تم تسجيل المصروف.');
    }

    public function edit(Expense $expense)
    {
        return view('expenses.form', ['expense' => $expense]);
    }

    public function update(Request $request, Expense $expense)
    {
        $expense->update($this->validated($request));
        ActivityLog::record('expense.update', $expense, 'تعديل مصروف: '.$expense->description);

        return redirect()->route('expenses.index')->with('success', 'تم تعديل المصروف.');
    }

    public function destroy(Expense $expense)
    {
        ActivityLog::record('expense.delete', $expense, 'حذف مصروف: '.$expense->description.' '.money($expense->amount));
        $expense->delete();

        return redirect()->route('expenses.index')->with('success', 'تم حذف المصروف.');
    }

    private function validated(Request $request): array
    {
        return $request->validate([
            'description' => 'required|string|max:190',
            'amount' => 'required|numeric|gt:0|max:1000000000',
            'spent_on' => 'required|date|before_or_equal:today',
            'category' => ['required', Rule::in(array_keys(Expense::CATEGORIES))],
            'method' => 'required|in:cash,card,transfer',
            'notes' => 'nullable|string|max:2000',
        ]);
    }
}
