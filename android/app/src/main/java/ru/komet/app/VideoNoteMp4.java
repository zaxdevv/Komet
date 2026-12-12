package ru.komet.app;

import java.io.File;
import java.io.IOException;
import java.io.RandomAccessFile;
import java.util.ArrayList;
import java.util.List;

final class VideoNoteMp4 {
    private static final int MOOV = 0x6d6f6f76;
    private static final int TRAK = 0x7472616b;
    private static final int EDTS = 0x65647473;
    private static final int FREE = 0x66726565;
    private static final int MDAT = 0x6d646174;

    static void prepare(File file) throws IOException {
        try (RandomAccessFile data = new RandomAccessFile(file, "rw")) {
            List<Long> edits = new ArrayList<>();
            boolean media = false;
            boolean tracks = false;
            for (Box root : boxes(data, 0, data.length())) {
                if (root.type == MDAT && root.end > root.body) media = true;
                if (root.type != MOOV) continue;
                for (Box track : boxes(data, root.body, root.end)) {
                    if (track.type != TRAK) continue;
                    tracks = true;
                    for (Box box : boxes(data, track.body, track.end)) {
                        if (box.type == EDTS) edits.add(box.start + 4);
                    }
                }
            }
            if (!media || !tracks) throw new IOException("Incomplete video note");
            for (long offset : edits) {
                data.seek(offset);
                data.writeInt(FREE);
            }
        }
    }

    private static List<Box> boxes(RandomAccessFile data, long start, long end) throws IOException {
        List<Box> result = new ArrayList<>();
        while (start < end) {
            if (end - start < 8) throw new IOException("Truncated MP4 header");
            data.seek(start);
            long size = data.readInt() & 0xffffffffL;
            int type = data.readInt();
            if (size == 1) size = data.readLong();
            else if (size == 0) size = end - start;
            long body = data.getFilePointer();
            if (size < body - start || size > end - start) throw new IOException("Invalid MP4 box");
            result.add(new Box(start, body, start + size, type));
            start += size;
        }
        return result;
    }

    private record Box(long start, long body, long end, int type) {}
}
