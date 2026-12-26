package com.itemtracker.item_tracker

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.annotation.RequiresApi
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.charset.StandardCharsets

class MainActivity : FlutterActivity() {

    companion object {
        private const val CHANNEL_NAME = "com.itemtracker/storage"
        private const val PREFS_NAME = "item_tracker_storage_prefs"
        private const val KEY_BACKUP_URI = "media_backup_uri"
        private const val BACKUP_FOLDER = "ItemTracker"
        private const val BACKUP_FILENAME = "items_backup.csv"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL_NAME,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "getSdkInt" -> result.success(Build.VERSION.SDK_INT)

                "writeBackupCsv" -> {
                    val content = call.argument<String>("content") ?: ""
                    result.success(writeBackupCsv(content))
                }

                "readBackupCsv" -> result.success(readBackupCsv())

                "getBackupDisplayInfo" -> result.success(
                    mapOf("path" to "Documents/$BACKUP_FOLDER/$BACKUP_FILENAME"),
                )

                else -> result.notImplemented()
            }
        }
    }

    private fun writeBackupCsv(content: String): Map<String, Any?> {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            writeMediaStoreBackup(content)
        } else {
            writeLegacyPublicBackup(content)
        }
    }

    private fun readBackupCsv(): Map<String, Any?> {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            readMediaStoreBackup()
        } else {
            readLegacyPublicBackup()
        }
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun writeMediaStoreBackup(content: String): Map<String, Any?> {
        val bytes = content.toByteArray(StandardCharsets.UTF_8)
        val displayPath = "Documents/$BACKUP_FOLDER/$BACKUP_FILENAME"
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

        // 1. Try previously stored MediaStore URI first, then query MediaStore.Files.
        val candidateUri = getSavedBackupUri(prefs) ?: findMediaStoreBackupUri()
        if (candidateUri != null) {
            try {
                contentResolver.openOutputStream(candidateUri, "wt")?.use { out ->
                    out.write(bytes)
                    out.flush()
                } ?: throw IllegalStateException("Unable to open backup stream")
                saveBackupUri(prefs, candidateUri)
                return mapOf("success" to true, "path" to displayPath)
            } catch (_: SecurityException) {
                // Previous install owns the file or permission revoked; create a fresh file owned by this install.
                prefs.edit().remove(KEY_BACKUP_URI).apply()
            } catch (_: Exception) {
                prefs.edit().remove(KEY_BACKUP_URI).apply()
            }
        }

        // 2. Insert a new MediaStore row under Documents/ItemTracker/.
        return try {
            val collection = MediaStore.Files.getContentUri("external")
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, BACKUP_FILENAME)
                put(MediaStore.MediaColumns.MIME_TYPE, "text/csv")
                put(
                    MediaStore.MediaColumns.RELATIVE_PATH,
                    "${Environment.DIRECTORY_DOCUMENTS}/$BACKUP_FOLDER",
                )
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }

            val newUri = contentResolver.insert(collection, values)
                ?: return mapOf(
                    "success" to false,
                    "path" to displayPath,
                    "error" to "Could not create MediaStore entry for backup.",
                )

            try {
                contentResolver.openOutputStream(newUri, "wt")?.use { out ->
                    out.write(bytes)
                    out.flush()
                } ?: throw IllegalStateException("Unable to open new backup stream")

                val doneValues = ContentValues().apply {
                    put(MediaStore.MediaColumns.IS_PENDING, 0)
                }
                contentResolver.update(newUri, doneValues, null, null)
                saveBackupUri(prefs, newUri)
                mapOf("success" to true, "path" to displayPath)
            } catch (e: Exception) {
                try {
                    contentResolver.delete(newUri, null, null)
                } catch (_: Exception) {}
                mapOf(
                    "success" to false,
                    "path" to displayPath,
                    "error" to (e.message ?: "Failed writing backup CSV."),
                )
            }
        } catch (e: Exception) {
            mapOf(
                "success" to false,
                "path" to displayPath,
                "error" to (e.message ?: "Failed writing MediaStore backup."),
            )
        }
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun readMediaStoreBackup(): Map<String, Any?> {
        val displayPath = "Documents/$BACKUP_FOLDER/$BACKUP_FILENAME"
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val uri = getSavedBackupUri(prefs) ?: findMediaStoreBackupUri()
            ?: return mapOf("found" to false, "path" to displayPath)

        return try {
            val text = contentResolver.openInputStream(uri)?.use { stream ->
                stream.bufferedReader(StandardCharsets.UTF_8).readText()
            }
            if (text.isNullOrBlank()) {
                mapOf("found" to false, "path" to displayPath)
            } else {
                mapOf(
                    "found" to true,
                    "content" to text,
                    "path" to displayPath,
                )
            }
        } catch (_: SecurityException) {
            mapOf(
                "found" to false,
                "path" to displayPath,
                "requiresPermission" to true,
            )
        } catch (_: Exception) {
            mapOf("found" to false, "path" to displayPath)
        }
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun findMediaStoreBackupUri(): Uri? {
        val collection = MediaStore.Files.getContentUri("external")
        val relative = "${Environment.DIRECTORY_DOCUMENTS}/$BACKUP_FOLDER"
        val projection = arrayOf(MediaStore.MediaColumns._ID)
        val selection =
            "${MediaStore.MediaColumns.DISPLAY_NAME} = ? AND " +
                "(${MediaStore.MediaColumns.RELATIVE_PATH} = ? OR ${MediaStore.MediaColumns.RELATIVE_PATH} = ?)"
        val selectionArgs = arrayOf(BACKUP_FILENAME, relative, "$relative/")

        return try {
            contentResolver.query(
                collection,
                projection,
                selection,
                selectionArgs,
                "${MediaStore.MediaColumns.DATE_MODIFIED} DESC",
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val id = cursor.getLong(0)
                    Uri.withAppendedPath(collection, id.toString())
                } else {
                    null
                }
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun getSavedBackupUri(prefs: android.content.SharedPreferences): Uri? {
        val raw = prefs.getString(KEY_BACKUP_URI, null) ?: return null
        return try {
            Uri.parse(raw)
        } catch (_: Exception) {
            null
        }
    }

    private fun saveBackupUri(prefs: android.content.SharedPreferences, uri: Uri) {
        prefs.edit().putString(KEY_BACKUP_URI, uri.toString()).apply()
    }

    @Suppress("DEPRECATION")
    private fun legacyBackupFile(): File {
        val docsDir =
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOCUMENTS)
        return File(File(docsDir, BACKUP_FOLDER), BACKUP_FILENAME)
    }

    private fun writeLegacyPublicBackup(content: String): Map<String, Any?> {
        val file = legacyBackupFile()
        return try {
            file.parentFile?.mkdirs()
            file.writeText(content, StandardCharsets.UTF_8)
            mapOf("success" to true, "path" to file.absolutePath)
        } catch (_: SecurityException) {
            mapOf(
                "success" to false,
                "path" to "Documents/$BACKUP_FOLDER/$BACKUP_FILENAME",
                "requiresPermission" to true,
                "error" to "Storage permission required on Android 7-9.",
            )
        } catch (e: Exception) {
            mapOf(
                "success" to false,
                "path" to "Documents/$BACKUP_FOLDER/$BACKUP_FILENAME",
                "error" to (e.message ?: "Failed writing legacy backup."),
            )
        }
    }

    private fun readLegacyPublicBackup(): Map<String, Any?> {
        val file = legacyBackupFile()
        return try {
            if (!file.exists() || !file.canRead()) {
                mapOf("found" to false, "path" to file.absolutePath)
            } else {
                val content = file.readText(StandardCharsets.UTF_8)
                if (content.isBlank()) {
                    mapOf("found" to false, "path" to file.absolutePath)
                } else {
                    mapOf(
                        "found" to true,
                        "content" to content,
                        "path" to file.absolutePath,
                    )
                }
            }
        } catch (_: SecurityException) {
            mapOf(
                "found" to false,
                "path" to "Documents/$BACKUP_FOLDER/$BACKUP_FILENAME",
                "requiresPermission" to true,
            )
        } catch (_: Exception) {
            mapOf("found" to false, "path" to file.absolutePath)
        }
    }
}
