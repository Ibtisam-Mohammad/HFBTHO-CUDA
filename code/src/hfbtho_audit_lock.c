/* Process-wide audit-state lock used by Fortran and native CUDA callbacks.
 *
 * The production build can run with USE_OPENMP=0 while CUDA HFBdiag worker
 * threads still enter the Fortran audit callbacks.  OpenMP CRITICAL comments
 * are inert in that build, so the audit ledger and byte counters need a lock
 * whose semantics do not depend on the Fortran OpenMP flag.
 */

static volatile int hfbtho_audit_state_lock = 0;

void hfbtho_gpu_audit_state_lock_c(void);
void hfbtho_gpu_audit_state_unlock_c(void);

void hfbtho_gpu_audit_state_lock_c(void)
{
    while (__sync_lock_test_and_set(&hfbtho_audit_state_lock, 1)) {
        while (hfbtho_audit_state_lock) {
            /* Every protected region is short and process-local. */
        }
    }
}

void hfbtho_gpu_audit_state_unlock_c(void)
{
    __sync_lock_release(&hfbtho_audit_state_lock);
}
