<?php

namespace App\Http\Controllers;

use App\Models\Service;
use Illuminate\Http\Request;

class ServiceController extends Controller
{
    public function index()
    {
        return view('services.index', ['services' => Service::orderBy('name')->get()]);
    }

    public function create()
    {
        return view('services.form', ['service' => new Service(['is_active' => true, 'doctor_percentage' => 0])]);
    }

    public function store(Request $request)
    {
        Service::create($this->validated($request));

        return redirect()->route('services.index')->with('success', 'تمت إضافة الخدمة.');
    }

    public function edit(Service $service)
    {
        return view('services.form', ['service' => $service]);
    }

    public function update(Request $request, Service $service)
    {
        $service->update($this->validated($request));

        return redirect()->route('services.index')->with('success', 'تم تعديل الخدمة.');
    }

    public function destroy(Service $service)
    {
        // Plan items keep their own copy of name and price, so removing a catalogue entry rewrites nothing.
        $service->delete();

        return redirect()->route('services.index')->with('success', 'تم حذف الخدمة.');
    }

    private function validated(Request $request): array
    {
        $data = $request->validate([
            'name' => 'required|string|max:160',
            'cost' => 'required|numeric|min:0|max:1000000000',
            'expense' => 'nullable|numeric|min:0|max:1000000000',
            'doctor_percentage' => 'nullable|numeric|between:0,100',
        ]);
        $data['expense'] = $data['expense'] ?? 0;
        $data['doctor_percentage'] = $data['doctor_percentage'] ?? 0;
        $data['is_active'] = $request->boolean('is_active');

        return $data;
    }
}
