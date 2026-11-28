package xyz.lynote.kidsplayground.updater;

import android.app.Activity;
import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Intent;
import android.content.pm.PackageInfo;
import android.database.Cursor;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.provider.Settings;
import android.provider.MediaStore;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.UsedByGodot;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;

public class UpdateInstallerPlugin extends GodotPlugin {
    private static final String BACKUP_FILE_NAME = "kids-playground-save-backup.json";

    public UpdateInstallerPlugin(Godot godot) {
        super(godot);
    }

    @Override
    public String getPluginName() {
        return "UpdateInstaller";
    }

    @UsedByGodot
    public int getVersionCode() {
        Activity appActivity = getActivity();
        if (appActivity == null) return 1;
        try {
            PackageInfo info = appActivity.getPackageManager().getPackageInfo(appActivity.getPackageName(), 0);
            if (Build.VERSION.SDK_INT >= 28) {
                return (int) info.getLongVersionCode();
            }
            return info.versionCode;
        } catch (Exception ignored) {
            return 1;
        }
    }

    @UsedByGodot
    public String getVersionName() {
        Activity appActivity = getActivity();
        if (appActivity == null) return "1.0.0";
        try {
            PackageInfo info = appActivity.getPackageManager().getPackageInfo(appActivity.getPackageName(), 0);
            return info.versionName == null ? "1.0.0" : info.versionName;
        } catch (Exception ignored) {
            return "1.0.0";
        }
    }

    @UsedByGodot
    public boolean canRequestPackageInstalls() {
        Activity appActivity = getActivity();
        if (appActivity == null) return false;
        if (Build.VERSION.SDK_INT < 26) return true;
        return appActivity.getPackageManager().canRequestPackageInstalls();
    }

    @UsedByGodot
    public void openInstallPermissionSettings() {
        Activity appActivity = getActivity();
        if (appActivity == null || Build.VERSION.SDK_INT < 26) return;
        Intent intent = new Intent(
            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
            Uri.parse("package:" + appActivity.getPackageName())
        );
        appActivity.startActivity(intent);
    }

    @UsedByGodot
    public boolean installApk(String path) {
        Activity appActivity = getActivity();
        if (appActivity == null) return false;
        if (!canRequestPackageInstalls()) {
            openInstallPermissionSettings();
            return false;
        }
        File file = new File(path);
        if (!file.exists() || !file.isFile()) return false;
        Uri uri = Uri.parse(
            "content://" + appActivity.getPackageName() + ".update-files/" + file.getName()
        );
        Intent intent = new Intent(Intent.ACTION_VIEW);
        intent.setDataAndType(uri, "application/vnd.android.package-archive");
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        appActivity.startActivity(intent);
        return true;
    }

    @UsedByGodot
    public boolean writeExternalBackup(String content) {
        Activity appActivity = getActivity();
        if (appActivity == null || content == null) return false;
        if (Build.VERSION.SDK_INT >= 29) {
            return writeBackupWithMediaStore(appActivity, content);
        }
        return writeBackupFile(content);
    }

    @UsedByGodot
    public String readExternalBackup() {
        Activity appActivity = getActivity();
        if (appActivity == null) return "";
        if (Build.VERSION.SDK_INT >= 29) {
            return readBackupWithMediaStore(appActivity);
        }
        return readBackupFile();
    }

    @UsedByGodot
    public String externalBackupLocation() {
        return "Download/" + BACKUP_FILE_NAME;
    }

    private boolean writeBackupWithMediaStore(Activity activity, String content) {
        ContentResolver resolver = activity.getContentResolver();
        Uri collection = MediaStore.Downloads.EXTERNAL_CONTENT_URI;
        Uri target = findBackupUri(activity);
        ContentValues values = new ContentValues();
        values.put(MediaStore.MediaColumns.DISPLAY_NAME, BACKUP_FILE_NAME);
        values.put(MediaStore.MediaColumns.MIME_TYPE, "application/json");
        values.put(MediaStore.MediaColumns.IS_PENDING, 1);
        try {
            if (target == null) {
                target = resolver.insert(collection, values);
            } else {
                resolver.update(target, values, null, null);
            }
            if (target == null) return false;
            OutputStream stream = resolver.openOutputStream(target, "wt");
            if (stream == null) return false;
            try {
                stream.write(content.getBytes(StandardCharsets.UTF_8));
                stream.flush();
            } finally {
                stream.close();
            }
            values.clear();
            values.put(MediaStore.MediaColumns.IS_PENDING, 0);
            resolver.update(target, values, null, null);
            return true;
        } catch (Exception ignored) {
            return false;
        }
    }

    private String readBackupWithMediaStore(Activity activity) {
        Uri target = findBackupUri(activity);
        if (target == null) return "";
        try {
            InputStream stream = activity.getContentResolver().openInputStream(target);
            if (stream == null) return "";
            try {
                byte[] buffer = new byte[8192];
                ByteArrayOutputStream result = new ByteArrayOutputStream();
                int read;
                while ((read = stream.read(buffer)) != -1) {
                    result.write(buffer, 0, read);
                }
                return result.toString(StandardCharsets.UTF_8.name());
            } finally {
                stream.close();
            }
        } catch (Exception ignored) {
            return "";
        }
    }

    private Uri findBackupUri(Activity activity) {
        String[] projection = new String[]{MediaStore.MediaColumns._ID};
        String selection = MediaStore.MediaColumns.DISPLAY_NAME + " = ?";
        try (Cursor cursor = activity.getContentResolver().query(
            MediaStore.Downloads.EXTERNAL_CONTENT_URI,
            projection,
            selection,
            new String[]{BACKUP_FILE_NAME},
            MediaStore.MediaColumns.DATE_MODIFIED + " DESC"
        )) {
            if (cursor == null || !cursor.moveToFirst()) return null;
            long id = cursor.getLong(0);
            return Uri.withAppendedPath(MediaStore.Downloads.EXTERNAL_CONTENT_URI, Long.toString(id));
        } catch (Exception ignored) {
            return null;
        }
    }

    private boolean writeBackupFile(String content) {
        try {
            File file = new File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                BACKUP_FILE_NAME
            );
            File parent = file.getParentFile();
            if (parent != null && !parent.exists() && !parent.mkdirs()) return false;
            try (FileOutputStream stream = new FileOutputStream(file, false)) {
                stream.write(content.getBytes(StandardCharsets.UTF_8));
                stream.flush();
            }
            return true;
        } catch (Exception ignored) {
            return false;
        }
    }

    private String readBackupFile() {
        try {
            File file = new File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                BACKUP_FILE_NAME
            );
            if (!file.isFile()) return "";
            try (FileInputStream stream = new FileInputStream(file)) {
                byte[] buffer = new byte[(int) file.length()];
                int offset = 0;
                while (offset < buffer.length) {
                    int read = stream.read(buffer, offset, buffer.length - offset);
                    if (read <= 0) break;
                    offset += read;
                }
                return new String(buffer, 0, offset, StandardCharsets.UTF_8);
            }
        } catch (Exception ignored) {
            return "";
        }
    }
}
