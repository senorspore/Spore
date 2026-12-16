//! Native proof-of-work helpers for the Spore protocol.

use blake2::digest::consts::U8;
use blake2::{Blake2b, Digest};
use std::slice;

type Blake2b64 = Blake2b<U8>;

pub const DEFAULT_POW_THRESHOLD: u64 = 0xFFFF_0000_0000_0000;

fn compute_work_value(root: &[u8; 32], work_le: &[u8; 8]) -> u64 {
    let mut hasher = Blake2b64::new();
    hasher.update(work_le);
    hasher.update(root);
    let digest = hasher.finalize();
    u64::from_le_bytes(digest[..8].try_into().unwrap())
}

/// Verify an 8-byte little-endian nonce against a 32-byte root.
///
/// A threshold of zero selects [`DEFAULT_POW_THRESHOLD`].
///
/// # Safety
/// `root_ptr` must point to 32 readable bytes and `work_ptr` to 8 readable
/// bytes, unless either pointer is null.
#[no_mangle]
pub unsafe extern "C" fn spore_pow_verify(
    root_ptr: *const u8,
    work_ptr: *const u8,
    threshold: u64,
) -> bool {
    if root_ptr.is_null() || work_ptr.is_null() {
        return false;
    }

    let mut root = [0; 32];
    let mut work = [0; 8];
    // The caller guarantees these pointers refer to readable buffers of the
    // specified lengths.
    unsafe {
        root.copy_from_slice(slice::from_raw_parts(root_ptr, 32));
        work.copy_from_slice(slice::from_raw_parts(work_ptr, 8));
    }

    let target = if threshold == 0 {
        DEFAULT_POW_THRESHOLD
    } else {
        threshold
    };
    compute_work_value(&root, &work) >= target
}

/// Find the first nonce, starting at zero, that meets the selected threshold.
///
/// A threshold of zero selects [`DEFAULT_POW_THRESHOLD`].
///
/// # Safety
/// `root_ptr` must point to 32 readable bytes and `out_work_ptr` to 8 writable
/// bytes, unless either pointer is null.
#[no_mangle]
pub unsafe extern "C" fn spore_pow_generate(
    root_ptr: *const u8,
    threshold: u64,
    out_work_ptr: *mut u8,
) -> bool {
    if root_ptr.is_null() || out_work_ptr.is_null() {
        return false;
    }

    let mut root = [0; 32];
    // The caller guarantees this pointer refers to a readable buffer of 32
    // bytes.
    unsafe {
        root.copy_from_slice(slice::from_raw_parts(root_ptr, 32));
    }

    let target = if threshold == 0 {
        DEFAULT_POW_THRESHOLD
    } else {
        threshold
    };

    let mut nonce: u64 = 0;
    loop {
        let work_le = nonce.to_le_bytes();
        if compute_work_value(&root, &work_le) >= target {
            // The caller guarantees this pointer refers to a writable buffer
            // of 8 bytes.
            unsafe {
                slice::from_raw_parts_mut(out_work_ptr, work_le.len()).copy_from_slice(&work_le);
            }
            return true;
        }
        nonce = nonce.wrapping_add(1);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn computes_blake2b_64_value_using_little_endian_digest_bytes() {
        let root: [u8; 32] = std::array::from_fn(|index| index as u8);
        let work: [u8; 8] = std::array::from_fn(|index| index as u8);

        assert_eq!(compute_work_value(&root, &work), 15_010_048_302_450_367_597);
    }

    #[test]
    fn generated_nonce_verifies_at_the_requested_threshold() {
        let root = [0; 32];
        let initial_work = [0; 8];
        let threshold = compute_work_value(&root, &initial_work);
        let mut work = [0xff; 8];

        let generated = unsafe { spore_pow_generate(root.as_ptr(), threshold, work.as_mut_ptr()) };
        assert!(generated);
        assert_eq!(work, initial_work);

        let verified = unsafe { spore_pow_verify(root.as_ptr(), work.as_ptr(), threshold) };
        assert!(verified);

        let rejected_threshold = threshold
            .checked_add(1)
            .expect("test vector threshold should not be u64::MAX");
        let rejected =
            unsafe { spore_pow_verify(root.as_ptr(), work.as_ptr(), rejected_threshold) };
        assert!(!rejected);
    }

    #[test]
    fn ffi_functions_reject_null_pointers() {
        assert!(!unsafe { spore_pow_verify(std::ptr::null(), std::ptr::null(), 1) });
        assert!(!unsafe { spore_pow_generate(std::ptr::null(), 1, std::ptr::null_mut()) });
    }
}
