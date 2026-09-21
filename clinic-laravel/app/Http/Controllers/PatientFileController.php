<?php

namespace App\Http\Controllers;

use App\Models\ActivityLog;
use App\Models\Patient;
use App\Models\PatientFile;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Illuminate\Validation\Rule;

/** Photos, radiographs, 3D scans (STL) and documents. Files live outside the web root and are served only to logged-in staff. */
class PatientFileController extends Controller
{
    private const EXTENSIONS = [
        'photo' => ['jpg', 'jpeg', 'png', 'webp'],
        'radiograph' => ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
        'model3d' => ['stl'],
        'document' => ['pdf', 'doc', 'docx'],
    ];

    public function store(Request $request, Patient $patient)
    {
        $kind = $request->input('kind');
        $data = $request->validate([
            'kind' => ['required', Rule::in(array_keys(PatientFile::KINDS))],
            'file' => ['required', 'file', 'max:61440', 'extensions:'.implode(',', self::EXTENSIONS[$kind] ?? ['jpg'])],
            'notes' => 'nullable|string|max:255',
        ]);

        $file = $request->file('file');
        $extension = Str::lower($file->getClientOriginalExtension());
        $path = $file->storeAs('patients/'.$patient->id, Str::uuid().'.'.$extension, 'local');

        $record = $patient->files()->create([
            'kind' => $data['kind'],
            'original_name' => Str::limit($file->getClientOriginalName(), 180, ''),
            'path' => $path,
            'mime' => $extension === 'stl' ? 'model/stl' : $file->getMimeType(),
            'size' => $file->getSize(),
            'notes' => $data['notes'] ?? null,
            'uploaded_by' => $request->user()->id,
        ]);
        ActivityLog::record('file.upload', $record, 'رفع '.(PatientFile::KINDS[$record->kind]).' للمريض '.$patient->name);

        return redirect()->to(route('patients.show', $patient).'#files')->with('success', 'تم رفع الملف.');
    }

    public function show(PatientFile $file)
    {
        abort_unless(Storage::disk('local')->exists($file->path), 404);
        $inline = $file->isImage() || $file->mime === 'application/pdf';

        return Storage::disk('local')->response(
            $file->path,
            $file->original_name,
            ['Content-Type' => $file->mime ?: 'application/octet-stream', 'X-Content-Type-Options' => 'nosniff'],
            $inline ? 'inline' : 'attachment',
        );
    }

    public function destroy(PatientFile $file)
    {
        $patient = $file->patient;
        Storage::disk('local')->delete($file->path);
        ActivityLog::record('file.delete', $file, 'حذف ملف '.$file->original_name);
        $file->delete();

        return redirect()->to(route('patients.show', $patient).'#files')->with('success', 'تم حذف الملف.');
    }
}
