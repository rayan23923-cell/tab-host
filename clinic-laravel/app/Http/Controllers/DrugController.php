<?php

namespace App\Http\Controllers;

use App\Models\Drug;
use Illuminate\Http\Request;

class DrugController extends Controller
{
    public function index(Request $request)
    {
        $q = trim((string) $request->query('q'));

        return view('drugs.index', [
            'drugs' => Drug::when($q !== '', fn ($query) => $query->where('name', 'like', '%'.$q.'%'))->orderBy('name')->paginate(25)->withQueryString(),
            'q' => $q,
        ]);
    }

    public function create()
    {
        return view('drugs.form', ['drug' => new Drug(['is_active' => true])]);
    }

    public function store(Request $request)
    {
        Drug::create($this->validated($request));

        return redirect()->route('drugs.index')->with('success', 'تمت إضافة الدواء.');
    }

    public function edit(Drug $drug)
    {
        return view('drugs.form', ['drug' => $drug]);
    }

    public function update(Request $request, Drug $drug)
    {
        $drug->update($this->validated($request));

        return redirect()->route('drugs.index')->with('success', 'تم تعديل الدواء.');
    }

    public function destroy(Drug $drug)
    {
        $drug->delete();

        return redirect()->route('drugs.index')->with('success', 'تم حذف الدواء.');
    }

    private function validated(Request $request): array
    {
        $data = $request->validate([
            'name' => 'required|string|max:160',
            'category' => 'nullable|string|max:80',
            'instructions' => 'nullable|string|max:255',
        ]);
        $data['pregnancy_warning'] = $request->boolean('pregnancy_warning');
        $data['is_active'] = $request->boolean('is_active');

        return $data;
    }
}
