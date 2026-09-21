@foreach(['success' => 'ok', 'warning' => 'warn', 'error' => 'bad'] as $key => $class)
    @if(session($key))<div class="flash flash-{{ $class }}" role="status">{{ session($key) }}<button type="button" class="flash-close" data-dismiss aria-label="إغلاق">×</button></div>@endif
@endforeach
@if(session('temporary_password'))
    <div class="flash flash-warn" role="status">
        كلمة المرور المؤقتة للمستخدم <strong>{{ session('temporary_password')['name'] }}</strong> (تُعرض مرة واحدة فقط):
        <code class="temp-pass">{{ session('temporary_password')['password'] }}</code>
        سيُطلب منه تغييرها عند أول دخول.
    </div>
@endif
@if($errors->any() && ! request()->routeIs('login'))
    <div class="flash flash-bad" role="alert"><strong>تعذّر الحفظ:</strong> يرجى تصحيح الحقول المظللة.</div>
@endif
