pub mod ump;
pub mod stream;

pub(crate) mod proto {
    pub mod misc {
        include!(concat!(env!("OUT_DIR"), "/misc.rs"));
    }
    pub mod vs {
        include!(concat!(env!("OUT_DIR"), "/video_streaming.rs"));
    }
}

pub use stream::{stream_audio, SabrStreamInfo, SabrError};
pub use ump::{UmpParser, UmpPart};
