//! Serde support for fixed development arrays longer than serde's built-in array impls.
use serde::{Deserialize, Deserializer, Serialize, Serializer};

pub(super) struct DevelopmentArray;

impl DevelopmentArray {
    pub(super) fn serialize<T, S, const N: usize>(
        values: &[T; N],
        serializer: S,
    ) -> Result<S::Ok, S::Error>
    where
        T: Serialize,
        S: Serializer,
    {
        values.as_slice().serialize(serializer)
    }

    pub(super) fn deserialize<'de, T, D, const N: usize>(
        deserializer: D,
    ) -> Result<[T; N], D::Error>
    where
        T: Deserialize<'de>,
        D: Deserializer<'de>,
    {
        let values = Vec::<T>::deserialize(deserializer)?;
        values.try_into().map_err(|values: Vec<T>| {
            serde::de::Error::invalid_length(values.len(), &"the expected fixed array length")
        })
    }
}
