pub const MEDIA_HEADER: u32 = 20;
pub const MEDIA: u32 = 21;
pub const MEDIA_END: u32 = 22;
pub const NEXT_REQUEST_POLICY: u32 = 35;
pub const FORMAT_INITIALIZATION_METADATA: u32 = 42;
pub const SABR_REDIRECT: u32 = 43;
pub const SABR_ERROR: u32 = 44;
pub const SABR_CONTEXT_UPDATE: u32 = 57;
pub const STREAM_PROTECTION_STATUS: u32 = 58;
pub const SABR_CONTEXT_SENDING_POLICY: u32 = 59;

pub fn read_varint(buf: &[u8]) -> Option<(u32, usize)> {
    let first = *buf.first()?;

    if first < 128 {

        Some((first as u32, 1))
    } else if first < 192 {

        let b1 = *buf.get(1)?;
        let value = (first as u32 & 0x3F) + 64 * b1 as u32;
        Some((value, 2))
    } else if first < 224 {

        let b1 = *buf.get(1)?;
        let b2 = *buf.get(2)?;
        let value = (first as u32 & 0x1F) + 32 * (b1 as u32 + 256 * b2 as u32);
        Some((value, 3))
    } else if first < 240 {

        let b1 = *buf.get(1)?;
        let b2 = *buf.get(2)?;
        let b3 = *buf.get(3)?;
        let value =
            (first as u32 & 0x0F) + 16 * (b1 as u32 + 256 * (b2 as u32 + 256 * b3 as u32));
        Some((value, 4))
    } else {

        if buf.len() < 5 {
            return None;
        }
        let value = u32::from_le_bytes([buf[1], buf[2], buf[3], buf[4]]);
        Some((value, 5))
    }
}

pub fn write_varint(out: &mut Vec<u8>, value: u32) {
    if value < 128 {

        out.push(value as u8);
    } else if value < 1 << 14 {

        let lo = value % 64;
        let hi = value / 64;
        out.push(128 | lo as u8);
        out.push(hi as u8);
    } else if value < 1 << 21 {

        let lo = value % 32;
        let rest = value / 32;
        let b1 = rest % 256;
        let b2 = rest / 256;
        out.push(192 | lo as u8);
        out.push(b1 as u8);
        out.push(b2 as u8);
    } else if value < 1 << 28 {

        let lo = value % 16;
        let rest = value / 16;
        let b1 = rest % 256;
        let rest = rest / 256;
        let b2 = rest % 256;
        let b3 = rest / 256;
        out.push(224 | lo as u8);
        out.push(b1 as u8);
        out.push(b2 as u8);
        out.push(b3 as u8);
    } else {

        out.push(240);
        out.extend_from_slice(&value.to_le_bytes());
    }
}

#[derive(Debug, Clone)]
pub struct UmpPart {
    pub part_type: u32,
    pub data: Vec<u8>,
}

pub struct UmpParser {
    buffer: Vec<u8>,
}

impl UmpParser {
    pub fn new() -> Self {
        Self { buffer: Vec::new() }
    }

    pub fn push(&mut self, data: &[u8]) {
        self.buffer.extend_from_slice(data);
    }

    pub fn next_part(&mut self) -> Option<UmpPart> {
        let buf = &self.buffer;

        let (part_type, type_len) = read_varint(buf)?;

        let (part_size, size_len) = read_varint(&buf[type_len..])?;

        let header_len = type_len + size_len;
        let total_len = header_len + part_size as usize;

        if buf.len() < total_len {
            return None;
        }

        let data = buf[header_len..total_len].to_vec();

        self.buffer.drain(..total_len);

        Some(UmpPart { part_type, data })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn roundtrip(value: u32) {
        let mut buf = Vec::new();
        write_varint(&mut buf, value);
        let (decoded, consumed) = read_varint(&buf).expect("should decode");
        assert_eq!(decoded, value, "value mismatch for {value}");
        assert_eq!(consumed, buf.len(), "consumed length mismatch for {value}");
    }

    #[test]
    fn varint_1_byte() {
        roundtrip(0);
        roundtrip(1);
        roundtrip(127);
    }

    #[test]
    fn varint_2_bytes() {
        roundtrip(128);
        roundtrip(1000);

        roundtrip(16383);
    }

    #[test]
    fn varint_3_bytes() {
        roundtrip(16384);
        roundtrip(100_000);

        roundtrip(2_097_151);
    }

    #[test]
    fn varint_4_bytes() {
        roundtrip(2_097_152);
        roundtrip(10_000_000);

        roundtrip(268_435_455);
    }

    #[test]
    fn varint_5_bytes() {
        roundtrip(268_435_456);
        roundtrip(u32::MAX);
    }

    #[test]
    fn read_varint_empty() {
        assert!(read_varint(&[]).is_none());
    }

    #[test]
    fn read_varint_short_buffer() {

        assert!(read_varint(&[0x80]).is_none());

        assert!(read_varint(&[0xF0, 0x01, 0x02]).is_none());
    }

    #[test]
    fn parser_single_part() {
        let mut out = Vec::new();
        write_varint(&mut out, MEDIA_HEADER);
        write_varint(&mut out, 4);
        out.extend_from_slice(&[0xDE, 0xAD, 0xBE, 0xEF]);

        let mut parser = UmpParser::new();
        parser.push(&out);

        let part = parser.next_part().expect("should yield a part");
        assert_eq!(part.part_type, MEDIA_HEADER);
        assert_eq!(part.data, vec![0xDE, 0xAD, 0xBE, 0xEF]);

        assert!(parser.next_part().is_none());
    }

    #[test]
    fn parser_multiple_parts() {
        let mut out = Vec::new();
        for i in 0..3 {
            write_varint(&mut out, MEDIA);
            write_varint(&mut out, 2);
            out.extend_from_slice(&[i, i + 10]);
        }

        let mut parser = UmpParser::new();
        parser.push(&out);

        for i in 0..3u8 {
            let part = parser.next_part().expect("should yield a part");
            assert_eq!(part.part_type, MEDIA);
            assert_eq!(part.data, vec![i, i + 10]);
        }
        assert!(parser.next_part().is_none());
    }

    #[test]
    fn parser_chunked_delivery() {

        let mut out = Vec::new();
        write_varint(&mut out, SABR_ERROR);
        write_varint(&mut out, 4);
        out.extend_from_slice(&[1, 2, 3, 4]);

        let mut parser = UmpParser::new();

        for (i, &byte) in out.iter().enumerate() {
            assert!(
                parser.next_part().is_none(),
                "should not yield before all bytes are pushed (byte {i})"
            );
            parser.push(&[byte]);
        }

        let part = parser.next_part().expect("should yield after all bytes");
        assert_eq!(part.part_type, SABR_ERROR);
        assert_eq!(part.data, vec![1, 2, 3, 4]);
    }

    #[test]
    fn parser_empty_body() {
        let mut out = Vec::new();
        write_varint(&mut out, MEDIA_END);
        write_varint(&mut out, 0);

        let mut parser = UmpParser::new();
        parser.push(&out);

        let part = parser.next_part().expect("should yield a part");
        assert_eq!(part.part_type, MEDIA_END);
        assert!(part.data.is_empty());
    }
}
