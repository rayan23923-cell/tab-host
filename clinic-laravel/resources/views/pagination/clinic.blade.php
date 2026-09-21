@if ($paginator->hasPages())
<nav class="pager" role="navigation" aria-label="الصفحات">
    @if ($paginator->onFirstPage())<span class="off">السابق</span>@else<a href="{{ $paginator->previousPageUrl() }}" rel="prev">السابق</a>@endif
    <span class="cur">صفحة {{ $paginator->currentPage() }} من {{ $paginator->lastPage() }}</span>
    @if ($paginator->hasMorePages())<a href="{{ $paginator->nextPageUrl() }}" rel="next">التالي</a>@else<span class="off">التالي</span>@endif
</nav>
@endif
