@props(['name', 'label', 'type' => 'text', 'value' => null, 'required' => false, 'hint' => null, 'id' => null])
@php $id = $id ?? 'f_'.str_replace(['[', ']', '.'], '_', $name); @endphp
<div {{ $attributes->only('class')->merge(['class' => 'field']) }}>
    <label for="{{ $id }}">{{ $label }}@if($required) <span class="req">*</span>@endif</label>
    @if($type === 'textarea')
        <textarea id="{{ $id }}" name="{{ $name }}" rows="3" @class(['invalid' => $errors->has($name)])>{{ old($name, $value) }}</textarea>
    @else
        <input id="{{ $id }}" type="{{ $type }}" name="{{ $name }}" value="{{ old($name, $value) }}" @required($required) @class(['invalid' => $errors->has($name)]) {{ $attributes->except('class') }}>
    @endif
    @if($hint)<small class="hint">{{ $hint }}</small>@endif
    @error($name)<small class="error">{{ $message }}</small>@enderror
</div>
