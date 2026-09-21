<?php

namespace App\Http\Controllers;

use App\Models\ActivityLog;
use Illuminate\Http\Request;

class ActivityLogController extends Controller
{
    public function index(Request $request)
    {
        $action = $request->query('action');

        return view('activity.index', [
            'logs' => ActivityLog::with('clinic')
                ->when($action, fn ($q) => $q->where('action', 'like', $action.'%'))
                ->orderByDesc('id')->paginate(40)->withQueryString(),
            'action' => $action,
        ]);
    }
}
