// SweetAlert2 helpers used through UiNotify (Blazor JS interop).
window.feeUi = {
    toast: function (icon, text) {
        Swal.fire({ toast: true, position: 'top-end', icon: icon, title: text, showConfirmButton: false, timer: 3500, timerProgressBar: true });
    },
    alert: function (icon, title, text) {
        return Swal.fire({ icon: icon, title: title, text: text, confirmButtonColor: '#1f4e79' });
    },
    confirm: async function (title, text, confirmText) {
        const r = await Swal.fire({ icon: 'question', title: title, text: text, showCancelButton: true, confirmButtonText: confirmText,
            cancelButtonText: 'Cancel', confirmButtonColor: '#1f4e79', reverseButtons: true, focusCancel: true });
        return r.isConfirmed === true;
    },
    // Saves a file streamed from .NET (DotNetStreamReference), e.g. the Excel export.
    downloadFile: async function (fileName, streamRef) {
        const buffer = await streamRef.arrayBuffer();
        const url = URL.createObjectURL(new Blob([buffer]));
        const a = document.createElement('a');
        a.href = url; a.download = fileName ?? 'download';
        document.body.appendChild(a); a.click(); a.remove();
        URL.revokeObjectURL(url);
    }
};
