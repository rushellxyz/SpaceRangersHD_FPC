package io.github.pakompom.spacerangershd;

import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.nio.file.attribute.FileTime;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.*;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.ScheduledThreadPoolExecutor;
import java.util.concurrent.TimeUnit;

/** Copies save slots over the local network with one atomic replacement per slot. */
final class SaveSync {
    static final int CODE_LENGTH = 6;
    private static final int PORT = 10255, BUFFER_SIZE = 65536, MAX_SAVES = 4096;
    private static final long MAX_SAVE_SIZE = 256L * 1024 * 1024;
    private static final String PROTOCOL = "RANGERS-SYNC-1";
    private static final ScheduledThreadPoolExecutor deadlines = new ScheduledThreadPoolExecutor(1, task -> {
        Thread thread = new Thread(task, "save-sync-timeout");
        thread.setDaemon(true);
        return thread;
    });

    static { deadlines.setRemoveOnCancelPolicy(true); }

    enum Choice { PHONE, PC, SKIP }

    interface Resolver {
        Choice choose(Entry phone, Entry pc) throws IOException;
    }

    static final class Entry {
        final String name, hash;
        final long modified, size;

        Entry(String name, String hash, long modified, long size) {
            this.name = name;
            this.hash = hash;
            this.modified = modified;
            this.size = size;
        }
    }

    private static final class Connection implements Closeable {
        final Socket socket = new Socket();
        final DataInputStream input;
        final DataOutputStream output;
        final ScheduledFuture<?> deadline;

        Connection(InetAddress address, String code, int command) throws IOException {
            try {
                socket.connect(new InetSocketAddress(address, PORT), 5000);
                socket.setSoTimeout(120000);
                input = new DataInputStream(new BufferedInputStream(socket.getInputStream()));
                output = new DataOutputStream(new BufferedOutputStream(socket.getOutputStream()));
                writeText(output, PROTOCOL);
                writeText(output, code);
                output.writeByte(command);
                // SO_TIMEOUT only bounds reads. Closing also unblocks an upload
                // when the peer stops receiving halfway through a file.
                deadline = deadlines.schedule(() -> {
                    try {
                        socket.close();
                    } catch (IOException ignored) {
                    }
                }, 125, TimeUnit.SECONDS);
            } catch (IOException | RuntimeException error) {
                try {
                    socket.close();
                } catch (IOException close) {
                    error.addSuppressed(close);
                }
                throw error;
            }
        }

        void checkStatus() throws IOException {
            String status = readText(input, 2048);
            if (!status.isEmpty())
                throw new IOException(status);
        }

        @Override
        public void close() throws IOException {
            deadline.cancel(false);
            socket.close();
        }
    }

    static InetAddress parseAddress(String text) throws UnknownHostException {
        String[] fields = text.trim().split("\\.", -1);
        byte[] address = new byte[4];
        if (fields.length != address.length)
            throw new UnknownHostException(text);
        for (int i = 0; i < fields.length; i++) {
            if (!fields[i].matches("[0-9]{1,3}"))
                throw new UnknownHostException(text);
            int value = Integer.parseInt(fields[i]);
            if (value > 255)
                throw new UnknownHostException(text);
            address[i] = (byte) value;
        }
        InetAddress result = InetAddress.getByAddress(address);
        if (!result.isSiteLocalAddress() && !result.isLinkLocalAddress() && !result.isLoopbackAddress())
            throw new UnknownHostException(text);
        return result;
    }

    static boolean validCode(String code) {
        return code.length() == CODE_LENGTH && code.matches("[0-9]+");
    }

    private static boolean validName(String name) {
        if (name.length() < 5 || name.startsWith(".") || !name.equals(name.trim())
            || name.getBytes(StandardCharsets.UTF_8).length > 255
            || !name.regionMatches(true, name.length() - 4, ".sav", 0, 4))
            return false;
        for (int i = 0; i < name.length(); i++) {
            char ch = name.charAt(i);
            if (ch < 32 || ch == 127 || "/\\:<>\"|?*".indexOf(ch) >= 0)
                return false;
        }
        return true;
    }

    private static boolean automatic(String name) {
        return name.equalsIgnoreCase("AutoSave.sav") || name.equalsIgnoreCase("TurnSave.sav");
    }

    private static void writeText(DataOutputStream output, String value) throws IOException {
        byte[] bytes = value.getBytes(StandardCharsets.UTF_8);
        output.writeInt(bytes.length);
        output.write(bytes);
    }

    private static String readText(DataInputStream input, int limit) throws IOException {
        int size = input.readInt();
        if (size < 0 || size > limit)
            throw new IOException("Invalid save sync message length");
        byte[] bytes = new byte[size];
        input.readFully(bytes);
        return new String(bytes, StandardCharsets.UTF_8);
    }

    private static Entry readEntry(DataInputStream input) throws IOException {
        String name = readText(input, 255), hash = readText(input, 40);
        long time = input.readLong(), size = input.readLong();
        if (!validName(name) || !hash.matches("[0-9a-f]{40}") || size <= 0 || size > MAX_SAVE_SIZE)
            throw new IOException("Invalid save sync file metadata");
        return new Entry(name, hash, time, size);
    }

    private static MessageDigest digest() {
        try {
            return MessageDigest.getInstance("SHA-1");
        } catch (NoSuchAlgorithmException error) {
            throw new IllegalStateException(error);
        }
    }

    private static String hash(MessageDigest digest) {
        StringBuilder result = new StringBuilder(40);
        for (byte value : digest.digest()) {
            result.append(Character.forDigit((value & 255) >>> 4, 16));
            result.append(Character.forDigit(value & 15, 16));
        }
        return result.toString();
    }

    private static void copy(InputStream input, OutputStream output, MessageDigest digest, long size)
        throws IOException {
        byte[] buffer = new byte[BUFFER_SIZE];
        while (size > 0) {
            int count = input.read(buffer, 0, (int) Math.min(size, buffer.length));
            if (count < 0)
                throw new EOFException("Incomplete save file");
            if (output != null)
                output.write(buffer, 0, count);
            digest.update(buffer, 0, count);
            size -= count;
        }
    }

    private static void add(Map<String, Entry> entries, Entry entry) throws IOException {
        if (entries.putIfAbsent(entry.name, entry) != null)
            throw new IOException("Ambiguous save name: " + entry.name);
    }

    private static Map<String, Entry> localEntries(Path directory) throws IOException {
        Map<String, Entry> entries = new TreeMap<>(String.CASE_INSENSITIVE_ORDER);
        try (DirectoryStream<Path> paths = Files.newDirectoryStream(directory)) {
            for (Path path : paths) {
                String name = path.getFileName().toString();
                if (!validName(name) || !Files.isRegularFile(path, LinkOption.NOFOLLOW_LINKS))
                    continue;
                long size = Files.size(path);
                if (size <= 0 || size > MAX_SAVE_SIZE)
                    continue;
                if (entries.size() >= MAX_SAVES)
                    throw new IOException("Too many saves");
                MessageDigest digest = digest();
                try (InputStream input = Files.newInputStream(path)) {
                    copy(input, null, digest, size);
                }
                long modified = Files.getLastModifiedTime(path).toMillis();
                add(entries, new Entry(name, hash(digest), modified, size));
            }
        }
        return entries;
    }

    private static Map<String, Entry> remoteEntries(InetAddress address, String code) throws IOException {
        Map<String, Entry> entries = new TreeMap<>(String.CASE_INSENSITIVE_ORDER);
        try (Connection connection = new Connection(address, code, 1)) {
            connection.output.flush();
            connection.checkStatus();
            int count = connection.input.readInt();
            if (count < 0 || count > MAX_SAVES)
                throw new IOException("Invalid PC save count");
            for (int i = 0; i < count; i++)
                add(entries, readEntry(connection.input));
        }
        return entries;
    }

    private static void upload(Path directory, InetAddress address, String code, Entry phone, Entry pc)
        throws IOException {
        try (Connection connection = new Connection(address, code, 3);
             InputStream file = Files.newInputStream(directory.resolve(phone.name))) {
            writeText(connection.output, pc == null ? phone.name : pc.name);
            writeText(connection.output, pc == null ? "" : pc.hash);
            writeText(connection.output, phone.hash);
            connection.output.writeLong(phone.modified);
            connection.output.writeLong(phone.size);
            connection.output.flush();
            connection.checkStatus();
            MessageDigest digest = digest();
            copy(file, connection.output, digest, phone.size);
            if (!hash(digest).equals(phone.hash))
                throw new IOException("Phone save changed during sync");
            connection.output.flush();
            connection.checkStatus();
        }
    }

    private static void download(Path directory, InetAddress address, String code, Entry pc, Entry phone)
        throws IOException {
        Path stage = Files.createTempFile(directory, ".sync-download-", ".tmp");
        try (Connection connection = new Connection(address, code, 2)) {
            writeText(connection.output, pc.name);
            writeText(connection.output, pc.hash);
            connection.output.flush();
            connection.checkStatus();
            Entry current = readEntry(connection.input);
            if (!current.name.equals(pc.name) || !current.hash.equals(pc.hash))
                throw new IOException("PC save changed during sync");
            MessageDigest digest = digest();
            try (FileOutputStream file = new FileOutputStream(stage.toFile())) {
                copy(connection.input, file, digest, current.size);
                file.getFD().sync();
            }
            if (!hash(digest).equals(current.hash))
                throw new IOException("Save checksum mismatch");
            Files.setLastModifiedTime(stage, FileTime.fromMillis(current.modified));
            Path destination = directory.resolve(phone == null ? pc.name : phone.name);
            if (phone == null && Files.exists(destination, LinkOption.NOFOLLOW_LINKS))
                throw new IOException("Phone save appeared during sync");
            Files.move(stage, destination, StandardCopyOption.ATOMIC_MOVE,
                       StandardCopyOption.REPLACE_EXISTING);
        } finally {
            Files.deleteIfExists(stage);
        }
    }

    private static Path saveDirectory(Path userDirectory) throws IOException {
        Files.createDirectories(userDirectory);
        if (!Files.isDirectory(userDirectory, LinkOption.NOFOLLOW_LINKS))
            throw new IOException("Invalid phone profile folder");
        Path directory = null;
        try (DirectoryStream<Path> entries = Files.newDirectoryStream(userDirectory)) {
            for (Path entry : entries) {
                if (entry.getFileName().toString().equalsIgnoreCase("Save")) {
                    if (directory != null)
                        throw new IOException("Ambiguous phone save folder");
                    directory = entry;
                }
            }
        }
        if (directory == null)
            directory = Files.createDirectory(userDirectory.resolve("Save"));
        if (!Files.isDirectory(directory, LinkOption.NOFOLLOW_LINKS))
            throw new IOException("Invalid phone save folder");
        return directory;
    }

    static int run(File userDirectory, InetAddress address, String code, Resolver resolver)
        throws IOException {
        Path directory = saveDirectory(userDirectory.toPath());
        Map<String, Entry> remote = remoteEntries(address, code), local = localEntries(directory);
        Set<String> names = new TreeSet<>(String.CASE_INSENSITIVE_ORDER);
        names.addAll(local.keySet());
        names.addAll(remote.keySet());
        int copied = 0;
        for (String name : names) {
            Entry phone = local.get(name), pc = remote.get(name);
            Choice choice;
            if (phone == null)
                choice = Choice.PC;
            else if (pc == null)
                choice = Choice.PHONE;
            else if (phone.hash.equals(pc.hash))
                continue;
            else if (automatic(name) && phone.modified != pc.modified)
                choice = phone.modified > pc.modified ? Choice.PHONE : Choice.PC;
            else
                choice = resolver.choose(phone, pc);
            if (choice == Choice.PHONE)
                upload(directory, address, code, phone, pc);
            else if (choice == Choice.PC)
                download(directory, address, code, pc, phone);
            else
                continue;
            copied++;
        }
        return copied;
    }

    private SaveSync() {}
}
