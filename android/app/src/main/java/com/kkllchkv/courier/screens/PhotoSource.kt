package com.kkllchkv.courier.screens

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.ImageDecoder
import android.net.Uri
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.lifecycle.compose.LifecycleResumeEffect
import com.kkllchkv.courier.AppModel
import com.kkllchkv.courier.DeliveryPhoto
import java.io.File
import java.io.IOException
import java.util.UUID
import kotlinx.coroutines.launch

/** The delivery photo: from the camera or from the gallery. */
class PhotoSource(
    val hasCamera: Boolean,
    val isCameraDenied: Boolean,
    val openCamera: () -> Unit,
    val openGallery: () -> Unit,
    val openSettings: () -> Unit,
)

/** [onResult] gets null after success and an explanation after a failure. */
@Composable
fun rememberPhotoSource(model: AppModel, orderId: String, onResult: (String?) -> Unit): PhotoSource {
    val context = LocalContext.current
    var isDenied by rememberSaveable { mutableStateOf(false) }
    // Android may close us while the camera is open, so the file name must survive.
    var shot by rememberSaveable { mutableStateOf<String?>(null) }

    fun save(makeJpeg: suspend () -> ByteArray) {
        // Not the scope of the screen: turning the phone must not lose the photo.
        model.scope.launch {
            val jpeg = try {
                makeJpeg()
            } catch (_: IOException) {
                return@launch onResult("Не удалось открыть это фото")
            } catch (_: SecurityException) {
                return@launch onResult("Не удалось открыть это фото")
            }
            try {
                model.outbox.addPhoto(jpeg, orderId)
                onResult(null)
            } catch (_: IOException) {
                onResult("Не удалось сохранить фото на телефоне. Проверьте свободное место")
            }
        }
    }

    val camera = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { isTaken ->
        val file = shot?.let { cameraFile(context, it) } ?: return@rememberLauncherForActivityResult
        shot = null
        if (!isTaken) {
            file.delete()
            return@rememberLauncherForActivityResult
        }
        save {
            try {
                DeliveryPhoto.jpeg(ImageDecoder.createSource(file))
            } finally {
                file.delete()
            }
        }
    }

    fun shoot() {
        val name = "${UUID.randomUUID()}.jpg"
        val file = cameraFile(context, name)
        file.parentFile?.mkdirs()
        shot = name
        try {
            camera.launch(FileProvider.getUriForFile(context, "${context.packageName}.files", file))
        } catch (_: ActivityNotFoundException) {
            shot = null
            onResult("На телефоне нет приложения камеры. Выберите фото из галереи")
        }
    }

    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { isGranted ->
        isDenied = !isGranted
        if (isGranted) shoot()
    }

    val gallery = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) save { DeliveryPhoto.jpeg(ImageDecoder.createSource(context.contentResolver, uri)) }
    }

    // The courier may have allowed the camera in the settings.
    LifecycleResumeEffect(Unit) {
        if (isDenied && isCameraAllowed(context)) isDenied = false
        onPauseOrDispose {}
    }

    val isFake = model.config.fakeCamera
    return PhotoSource(
        hasCamera = isFake || context.packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY),
        isCameraDenied = isDenied,
        openCamera = {
            when {
                isFake -> save { DeliveryPhoto.fake() }
                isCameraAllowed(context) -> shoot()
                else -> permission.launch(Manifest.permission.CAMERA)
            }
        },
        openGallery = {
            gallery.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
        },
        openSettings = {
            val app = Uri.fromParts("package", context.packageName, null)
            context.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, app))
        },
    )
}

@Composable
fun PhotoButtons(photo: PhotoSource, enabled: Boolean) {
    if (photo.isCameraDenied) {
        Text(
            "Нет доступа к камере. Разрешите его в Настройках или выберите фото из галереи",
            Modifier.testTag(Ids.Order.CAMERA_DENIED),
        )
        SecondButton("Открыть Настройки", Ids.Order.OPEN_SETTINGS, onClick = photo.openSettings)
    }
    if (photo.hasCamera) SecondButton("Снять фото", Ids.Order.CAMERA, enabled, photo.openCamera)
    SecondButton("Выбрать из галереи", Ids.Order.LIBRARY, enabled, photo.openGallery)
}

private fun cameraFile(context: Context, name: String) = File(File(context.cacheDir, "camera"), name)

private fun isCameraAllowed(context: Context) =
    ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED
