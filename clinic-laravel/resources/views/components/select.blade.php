@props(['name', 'label', 'options' => [], 'value' => null, 'required' => false, 'placeholder' => null, 'id' => null])
@php $id = $id ?? 'f_'.str_replace(['[', ']', '.'], '_', $name); $current = (string) old($name, $value); @endphp
<div {{ $attributes->only('class')->merge(['class' => 'field']) }}>
    <label for="{{ $id }}">{{ $label }}@if($required) <span class="req">*</span>@endif</label>
    <select id="{{ $id }}" name="{{ $name }}" @required($required) @class(['invalid' => $errors->has($name)]) {{ $attributes->except('class') }}>
        @if($placeholder !== null)<option value="">{{ $placeholder }}</option>@endif
        @foreach($options as $key => $text)
            <option value="{{ $key }}" @selected($current === (string) $key)>{{ $text }}</option>
        @endforeach
    </select>
    @error($name)<small class="error">{{ $message }}</small>@enderror
</div>
