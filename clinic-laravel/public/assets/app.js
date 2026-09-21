/* Behaviour for the clinic pages. No inline scripts: the CSP only allows this file. */
(function () {
    'use strict';

    // Any form or button asking for confirmation before it is sent.
    document.addEventListener('submit', function (e) {
        var msg = e.target.getAttribute && e.target.getAttribute('data-confirm');
        if (msg && !window.confirm(msg)) { e.preventDefault(); }
    });

    document.addEventListener('click', function (e) {
        var t = e.target.closest('[data-print]');
        if (t) { window.print(); return; }
        t = e.target.closest('[data-dismiss]');
        if (t) { t.parentElement.remove(); return; }
        t = e.target.closest('[data-toggle-password]');
        if (t) {
            var input = document.getElementById(t.getAttribute('data-toggle-password'));
            var show = input.type === 'password';
            input.type = show ? 'text' : 'password';
            t.textContent = show ? 'إخفاء' : 'إظهار';
        }
    });

    // <select data-autosubmit> sends its form as soon as it changes (appointment status).
    document.addEventListener('change', function (e) {
        if (e.target.matches('select[data-autosubmit]')) { e.target.form.submit(); }
    });

    // Success messages fade away by themselves; warnings and errors stay until closed.
    setTimeout(function () { document.querySelectorAll('.flash-ok').forEach(function (n) { n.remove(); }); }, 6000);

    // ---------- dynamic rows (treatment plan items, prescription items) ----------
    function nextIndex(container) {
        var n = parseInt(container.getAttribute('data-next') || '0', 10);
        container.setAttribute('data-next', String(n + 1));
        return n;
    }
    function addRow(templateId) {
        var tpl = document.getElementById(templateId);
        var container = document.querySelector('[data-rows="' + templateId + '"]');
        if (!tpl || !container) { return; }
        var html = tpl.innerHTML.split('__i__').join(String(nextIndex(container)));
        var holder = document.createElement('div');
        holder.innerHTML = html.trim();
        container.appendChild(holder.firstElementChild);
        updatePlanTotal();
    }
    document.addEventListener('click', function (e) {
        var add = e.target.closest('[data-add-row]');
        if (add) { addRow(add.getAttribute('data-add-row')); return; }
        var rm = e.target.closest('[data-remove-row]');
        if (rm) { rm.parentElement.remove(); updatePlanTotal(); }
    });
    // Start each dynamic list with one empty row.
    document.querySelectorAll('[data-rows]').forEach(function (c) { addRow(c.getAttribute('data-rows')); });

    // Choosing a service fills the row from the price list.
    document.addEventListener('change', function (e) {
        var sel = e.target.closest('[data-service-pick]');
        if (!sel) { return; }
        var opt = sel.options[sel.selectedIndex];
        var row = sel.parentElement;
        if (!opt.value) { return; }
        row.querySelector('[name$="[name]"]').value = opt.getAttribute('data-name');
        row.querySelector('[name$="[cost]"]').value = opt.getAttribute('data-cost');
        row.querySelector('[name$="[expense]"]').value = opt.getAttribute('data-expense');
        row.querySelector('[name$="[doctor_percentage]"]').value = opt.getAttribute('data-pct');
        updatePlanTotal();
    });
    document.addEventListener('input', function (e) { if (e.target.matches('[data-cost]')) { updatePlanTotal(); } });
    function updatePlanTotal() {
        var out = document.querySelector('[data-plan-total]');
        if (!out) { return; }
        var sum = 0;
        document.querySelectorAll('[data-plan-form] [data-cost]').forEach(function (i) { sum += parseFloat(i.value) || 0; });
        out.textContent = sum.toLocaleString('en-US');
    }

    // ---------- dental chart ----------
    document.querySelectorAll('[data-chart]').forEach(function (chart) {
        if (chart.getAttribute('data-readonly') === '1') { return; }
        var brush = 'caries';
        var inputs = chart.querySelector('[data-chart-inputs]');
        chart.querySelectorAll('[data-brush]').forEach(function (b) {
            b.addEventListener('click', function () {
                brush = b.getAttribute('data-brush');
                chart.querySelectorAll('[data-brush]').forEach(function (o) { o.classList.toggle('on', o === b); });
            });
        });
        chart.querySelectorAll('.tooth').forEach(function (tooth) {
            tooth.addEventListener('click', function () {
                var id = tooth.getAttribute('data-tooth');
                var status = tooth.getAttribute('data-status') === brush ? 'healthy' : brush;
                tooth.setAttribute('data-status', status);
                var existing = inputs.querySelector('input[name="dental_chart[' + id + ']"]');
                if (status === 'healthy') { if (existing) { existing.remove(); } return; }
                if (!existing) {
                    existing = document.createElement('input');
                    existing.type = 'hidden';
                    existing.name = 'dental_chart[' + id + ']';
                    inputs.appendChild(existing);
                }
                existing.value = status;
            });
        });
    });

    // ---------- payments: the dollar rate only matters for dollar payments ----------
    document.querySelectorAll('[data-payment-form]').forEach(function (form) {
        var currency = form.querySelector('[name="currency"]');
        var rate = form.querySelector('[name="exchange_rate"]');
        function sync() { rate.closest('.field').style.display = currency.value === 'USD' ? '' : 'none'; }
        currency.addEventListener('change', sync);
        sync();
    });
})();
